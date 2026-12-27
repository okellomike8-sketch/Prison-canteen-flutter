import '../widgets/booking_notification_bar.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../widgets/back_nav_helper.dart';
import 'package:camera/camera.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:signature/signature.dart';

import '../canteen_catalog.dart';
import '../utils/excel_exporter.dart';
import '../models/portal_models.dart';
import '../widgets/master_page.dart';

class AdminDashboard extends StatefulWidget {
  const AdminDashboard({super.key});

  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  final BookingNotificationController _adminNotificationController = BookingNotificationController();
  String _ledgerSearchQuery = '';

  static const Color _maroon = Color(0xFF7A001E);
  static final NumberFormat _currencyFormat = NumberFormat('#,##0', 'en_US');
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _searchController = TextEditingController();

  // 0 = Bookings, 1 = Inmate Directory, 2 = Users & Visitors, 3 = Canteen Items, 4 = Ledger
  int _selectedSection = 0;
  String _selectedStation = 'All Stations';
  String _searchQuery = '';
  Uint8List? _recoveredPhotoBytes;
  String _recoveredPhotoBase64 = '';
  String? _editingInmateDocId;

  Future<Uint8List?> _capturePhotoInApp(BuildContext hostContext) async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        if (!mounted) return null;
        ScaffoldMessenger.of(hostContext).showSnackBar(
          const SnackBar(
            duration: Duration(seconds: 8),
            content: Text('No camera found on this device.'),
            backgroundColor: Colors.red,
          ),
        );
        return null;
      }
      final CameraDescription chosen = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        chosen,
        ResolutionPreset.medium,
        enableAudio: false,
      );
      await controller.initialize();
      if (!hostContext.mounted) {
        await controller.dispose();
        return null;
      }
      final XFile? captured = await showDialog<XFile?>(
        context: hostContext,
        barrierDismissible: false,
        builder: (dialogCtx) {
          bool isCapturing = false;
          return StatefulBuilder(
            builder: (ctx, setDialogState) {
              return AlertDialog(
                title: const Text('Capture Prisoner Photo'),
                content: SizedBox(
                  width: 320,
                  height: 360,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: CameraPreview(controller),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: isCapturing
                        ? null
                        : () => Navigator.of(dialogCtx).pop(null),
                    child: const Text('Cancel'),
                  ),
                  ElevatedButton.icon(
                    onPressed: isCapturing
                        ? null
                        : () async {
                            setDialogState(() => isCapturing = true);
                            try {
                              final file = await controller.takePicture();
                              if (dialogCtx.mounted) {
                                Navigator.of(dialogCtx).pop(file);
                              }
                            } catch (_) {
                              if (dialogCtx.mounted) {
                                Navigator.of(dialogCtx).pop(null);
                              }
                            }
                          },
                    icon: const Icon(Icons.camera_alt),
                    label: Text(isCapturing ? 'Capturing...' : 'Snap Photo'),
                  ),
                ],
              );
            },
          );
        },
      );
      await controller.dispose();
      if (captured == null) return null;
      return await captured.readAsBytes();
    } catch (e) {
      if (!mounted) return null;
      ScaffoldMessenger.of(hostContext).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 8),
          content: Text('In-app camera error: '),
          backgroundColor: Colors.red,
        ),
      );
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkLostCameraPhoto());
  }

  Future<void> _checkLostCameraPhoto() async {
    try {
      final lost = await _picker.retrieveLostData();
      if (!lost.isEmpty && lost.file != null) {
        final bytes = await lost.file!.readAsBytes();
        if (bytes.isEmpty) return;
        final encoded = base64Encode(bytes);
        if (!mounted) return;
        setState(() {
          _selectedSection = 1;
          _recoveredPhotoBytes = bytes;
          _recoveredPhotoBase64 = encoded;
        });
        // ignore: use_build_context_synchronously
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Recovered photo (${(bytes.length / 1024).toStringAsFixed(1)} KB). Opening Prisoner form...'),
            backgroundColor: Colors.green,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 250));
        if (!mounted) return;
        DocumentSnapshot? editSnap;
        if (_editingInmateDocId != null && _editingInmateDocId!.trim().isNotEmpty) {
          editSnap = await FirebaseFirestore.instance.collection('inmates').doc(_editingInmateDocId!.trim()).get();
        }
        if (!mounted) return;
        await _openPrisonerForm(existingDoc: editSnap);
        _editingInmateDocId = null;
      }
    } catch (e) {
      if (!mounted) return;
      // ignore: use_build_context_synchronously
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not attach recovered photo: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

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
    final name =
        '${data['fullName'] ?? ''} ${data['prisonerName'] ?? ''} ${data['name'] ?? ''}'
            .toLowerCase();
    final inmateNo = '${data['inmateNo'] ?? ''} $fallbackId'.toLowerCase();
    final accountNo = (data['accountNo'] ?? '').toString().toLowerCase();
    final receiptRef = (data['receiptRef'] ?? '').toString().toLowerCase();
    final email = (data['email'] ?? '').toString().toLowerCase();
    final phone = (data['phoneNumber'] ?? '').toString().toLowerCase();
    final role = (data['role'] ?? '').toString().toLowerCase();
    return name.contains(q) ||
        inmateNo.contains(q) ||
        accountNo.contains(q) ||
        receiptRef.contains(q) ||
        email.contains(q) ||
        phone.contains(q) ||
        role.contains(q);
  }

  Future<void> _updateBookingStatus(
    String docId,
    String nextStatus, {
    String? rejectionReason,
  }) async {
    final Map<String, dynamic> updates = {
      'fulfillmentStatus': nextStatus,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (nextStatus == 'APPROVED' || nextStatus == 'PROCESSING') {
      updates['paymentStatus'] = 'VERIFIED';
      updates['verifiedAt'] = FieldValue.serverTimestamp();
      updates['refundHold'] = false;
    } else if (nextStatus == 'DELIVERED') {
      updates['deliveredAt'] = FieldValue.serverTimestamp();
      updates['refundHold'] = false;
    } else if (nextStatus == 'REJECTED') {
      updates['paymentStatus'] = 'HELD_FOR_REFUND';
      updates['refundHold'] = true;
      updates['refundConfirmed'] = false;
      updates['rejectedAt'] = FieldValue.serverTimestamp();
      if (rejectionReason != null && rejectionReason.trim().isNotEmpty) {
        updates['rejectionReason'] = rejectionReason.trim();
      }
    }
    final bookingRef = FirebaseFirestore.instance
        .collection('canteen_bookings')
        .doc(docId);
    await bookingRef.update(updates);
    if (nextStatus == 'DELIVERED') {
      final snap = await bookingRef.get();
      final bookingData = snap.data();
      if (bookingData != null) {
        await _recordDeliveryLedgerEntry(docId, bookingData);
      }
    }
  }

  // Triggered from held-refund booking actions
  Future<void> _confirmBookingRefund(String docId) async {
    await FirebaseFirestore.instance
        .collection('canteen_bookings')
        .doc(docId)
        .update({
      'paymentStatus': 'REFUNDED',
      'refundHold': false,
      'refundConfirmed': true,
      'refundedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Widget _buildStatColumn(String label, String value, Color valueColor) {
    return Column(
      children: [
        Text(
          label,
          style: const TextStyle(color: Colors.white70, fontSize: 11),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            color: valueColor,
            fontSize: 15,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }

  Widget _buildPrisonerAvatar(Map<String, dynamic> prisoner) {
    final rawBase64 = (prisoner['photoBase64'] ?? '').toString();
    if (rawBase64.isNotEmpty) {
      try {
        return ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.memory(
            base64Decode(rawBase64),
            width: 56,
            height: 68,
            fit: BoxFit.cover,
          ),
        );
      } catch (_) {}
    }

    return Container(
      width: 56,
      height: 68,
      decoration: BoxDecoration(
        color: _maroon.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _maroon.withValues(alpha: 0.3)),
      ),
      child: const Icon(Icons.person, color: _maroon, size: 30),
    );
  }

  Future<void> _openPrisonerForm({
    DocumentSnapshot? existingDoc,
  }) async {
    final existing =
        existingDoc != null ? _docMap(existingDoc) : <String, dynamic>{};
    final isEditing = existingDoc != null;
    _editingInmateDocId = isEditing ? existingDoc.id : null;

    String stationValue =
        (existing['prisonStation'] ?? 'Luzira Upper Prison').toString();
    if (stationValue == 'All Stations') {
      stationValue = 'Luzira Upper Prison';
    }
    final stationsOnly = PortalModels.prisonStations
        .where((s) => s != 'All Stations')
        .toList();

    final inmateNoController = TextEditingController(
      text: (existing['inmateNo'] ?? existingDoc?.id ?? '').toString(),
    );
    final accountNoController = TextEditingController(
      text: (existing['accountNo'] ?? '').toString(),
    );
    final fullNameController = TextEditingController(
      text: (existing['fullName'] ?? '').toString(),
    );
    final ageController = TextEditingController(
      text: (existing['age'] ?? '').toString(),
    );
    final offenceController = TextEditingController(
      text: (existing['offence'] ?? '').toString(),
    );
    final originController = TextEditingController(
      text: (existing['origin'] ?? '').toString(),
    );
    final nextOfKinController = TextEditingController(
      text: (existing['nextOfKin'] ?? '').toString(),
    );
    final relativeContactController = TextEditingController(
      text: (existing['relativeContact'] ?? '').toString(),
    );

    final signatureController = SignatureController(
      penStrokeWidth: 3.5,
      penColor: Colors.black,
      exportBackgroundColor: Colors.white,
    );

    final matchesRecoveredEdit = isEditing && _editingInmateDocId != null && existingDoc.id == _editingInmateDocId;
    Uint8List? pickedPhotoBytes = (!isEditing || matchesRecoveredEdit) ? _recoveredPhotoBytes : null;
    String photoBase64 = ((!isEditing || matchesRecoveredEdit) && _recoveredPhotoBase64.isNotEmpty)
        ? _recoveredPhotoBase64
        : (existing['photoBase64'] ?? '').toString();
    if (!isEditing || matchesRecoveredEdit) {
      _recoveredPhotoBytes = null;
      _recoveredPhotoBase64 = '';
    }
    String existingSignatureBase64 =
        (existing['signatureBase64'] ?? '').toString();
    String thumbprintStatus =
        (existing['thumbprintStatus'] ?? 'OPTIONAL_HOOK_NO_HARDWARE')
            .toString();
    String thumbprintBase64 = (existing['thumbprintBase64'] ?? '').toString();
    bool isSaving = false;

    Future<void> pickPhoto(
      ImageSource source,
      void Function(void Function()) setModalState, {
      bool fetchLatestFromDevice = false,
    }) async {
      try {
        if (fetchLatestFromDevice && existingDoc != null) {
          final freshSnap = await FirebaseFirestore.instance
              .collection('inmates')
              .doc(existingDoc.id)
              .get();
          final freshData = freshSnap.data();
          final savedB64 = (freshData?['photoBase64'] ?? '').toString();
          if (savedB64.isNotEmpty) {
            setModalState(() {
              photoBase64 = savedB64;
              pickedPhotoBytes = base64Decode(savedB64);
            });
            if (!mounted) return;
            // ignore: use_build_context_synchronously
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Fetched saved photo from prisoner profile.'),
                backgroundColor: Colors.green,
              ),
            );
            return;
          }
        }

        Uint8List? bytes;
        if (source == ImageSource.camera) {
          bytes = await _capturePhotoInApp(context);
        } else {
          XFile? photo = await _picker.pickImage(
            source: source,
            maxWidth: 640,
            maxHeight: 640,
            imageQuality: 75,
            requestFullMetadata: false,
          );
          if (photo == null) {
            final lost = await _picker.retrieveLostData();
            if (!lost.isEmpty && lost.file != null) {
              photo = lost.file;
            }
          }
          if (photo != null) {
            bytes = await photo.readAsBytes();
          }
        }
        if (bytes != null && bytes.isNotEmpty) {
          setModalState(() {
            final encoded = base64Encode(bytes!);
            pickedPhotoBytes = bytes;
            photoBase64 = encoded;
          });
        } else {
          if (!mounted) return;
          // ignore: use_build_context_synchronously
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('No photo returned. Try Camera again or tap Fetch Photo.'),
              backgroundColor: Colors.orange,
            ),
          );
        }
      } catch (e) {
        if (!mounted) return;
        // ignore: use_build_context_synchronously
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Photo capture/fetch failed: $e'),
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
                    Text(
                      isEditing
                          ? 'Edit Prisoner Details'
                          : 'Register New Prisoner',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: _maroon,
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: stationValue,
                      decoration: const InputDecoration(
                        labelText: 'Prison Station / Facility',
                      ),
                      items: stationsOnly
                          .map(
                            (s) => DropdownMenuItem(value: s, child: Text(s)),
                          )
                          .toList(),
                      onChanged: isSaving
                          ? null
                          : (val) {
                              if (val != null) {
                                setModalState(() => stationValue = val);
                              }
                            },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: inmateNoController,
                      enabled: !isEditing,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                        labelText: 'Inmate Number / ID *',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: accountNoController,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                        labelText: 'Financial Account No (e.g. ACC-...) ',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: fullNameController,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Full Name *',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: ageController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Age'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: offenceController,
                      decoration: const InputDecoration(labelText: 'Offence'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: originController,
                      decoration: const InputDecoration(
                        labelText: 'District / Origin',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: nextOfKinController,
                      decoration: const InputDecoration(
                        labelText: 'Next of Kin',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: relativeContactController,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Relative Contact',
                      ),
                    ),
                    const Divider(height: 24),
                    const Text(
                      '1. Prisoner Photo (Camera, Gallery or Fetch)',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ElevatedButton.icon(
                          onPressed: isSaving
                              ? null
                              : () => pickPhoto(
                                    ImageSource.camera,
                                    setModalState,
                                  ),
                          icon: const Icon(Icons.camera_alt),
                          label: const Text('Camera'),
                        ),
                        OutlinedButton.icon(
                          onPressed: isSaving
                              ? null
                              : () => pickPhoto(
                                    ImageSource.gallery,
                                    setModalState,
                                  ),
                          icon: const Icon(
                            Icons.photo_library,
                            color: _maroon,
                          ),
                          label: const Text(
                            'Gallery',
                            style: TextStyle(color: _maroon),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: isSaving
                              ? null
                              : () => pickPhoto(
                                    ImageSource.gallery,
                                    setModalState,
                                    fetchLatestFromDevice: true,
                                  ),
                          icon: const Icon(
                            Icons.download,
                            color: _maroon,
                          ),
                          label: const Text(
                            'Fetch Photo',
                            style: TextStyle(color: _maroon),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (pickedPhotoBytes != null)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.memory(
                          pickedPhotoBytes!,
                          height: 110,
                          fit: BoxFit.cover,
                        ),
                      )
                    else if (photoBase64.isNotEmpty)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.memory(
                          base64Decode(photoBase64),
                          height: 110,
                          fit: BoxFit.cover,
                        ),
                      )
                    else
                      const Text(
                        'No prisoner photo attached yet.',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.black54,
                        ),
                      ),
                    const SizedBox(height: 16),
                    const Text(
                      '2. Prisoner Signature',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      height: 140,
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
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          existingSignatureBase64.isNotEmpty &&
                                  signatureController.isEmpty
                              ? 'Saved signature on file (draw to replace)'
                              : 'Draw signature in box above',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Colors.black54,
                          ),
                        ),
                        TextButton(
                          onPressed: isSaving
                              ? null
                              : () => signatureController.clear(),
                          child: const Text(
                            'Clear',
                            style: TextStyle(color: _maroon),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      '3. Thumbprint Biometric Hook (Non-Blocking)',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF9FA),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: _maroon.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.fingerprint,
                            color: _maroon,
                            size: 28,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Status: $thumbprintStatus',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          TextButton(
                            onPressed: isSaving
                                ? null
                                : () {
                                    setModalState(() {
                                      thumbprintStatus =
                                          'QUEUED_FOR_SCANNER_SDK';
                                      thumbprintBase64 = '';
                                    });
                                  },
                            child: const Text(
                              'Queue Hook',
                              style: TextStyle(color: _maroon),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    isSaving
                        ? const Center(
                            child: CircularProgressIndicator(
                              color: _maroon,
                            ),
                          )
                        : ElevatedButton.icon(
                            onPressed: () async {
                              final inmateNo = inmateNoController.text
                                  .trim()
                                  .toUpperCase();
                              final fullName = fullNameController.text.trim();

                              if (inmateNo.isEmpty || fullName.isEmpty) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Inmate Number and Full Name are required.',
                                    ),
                                    backgroundColor: Colors.red,
                                  ),
                                );
                                return;
                              }

                              setModalState(() => isSaving = true);
                              try {
                                String finalSignature =
                                    existingSignatureBase64;
                                if (signatureController.isNotEmpty) {
                                  final sigBytes =
                                      await signatureController.toPngBytes();
                                  if (sigBytes != null &&
                                      sigBytes.isNotEmpty) {
                                    finalSignature = base64Encode(sigBytes);
                                  }
                                }

                                final payload = <String, dynamic>{
                                  'prisonStation': stationValue,
                                  'inmateNo': inmateNo,
                                  'accountNo': accountNoController.text
                                      .trim()
                                      .toUpperCase(),
                                  'fullName': fullName,
                                  'age': ageController.text.trim(),
                                  'offence': offenceController.text.trim(),
                                  'origin': originController.text.trim(),
                                  'nextOfKin':
                                      nextOfKinController.text.trim(),
                                  'relativeContact':
                                      relativeContactController.text.trim(),
                                  'photoBase64': photoBase64,
                                  'signatureBase64': finalSignature,
                                  'thumbprintStatus': thumbprintStatus,
                                  'thumbprintBase64': thumbprintBase64,
                                  'updatedAt': FieldValue.serverTimestamp(),
                                };

                                if (!isEditing || matchesRecoveredEdit) {
                                  payload['createdAt'] =
                                      FieldValue.serverTimestamp();
                                }

                                final targetDocId = (isEditing && existingDoc.id.trim().isNotEmpty)
                                    ? existingDoc.id
                                    : inmateNo;
                                await FirebaseFirestore.instance
                                    .collection('inmates')
                                    .doc(targetDocId)
                                    .set(
                                      payload,
                                      SetOptions(merge: true),
                                    );

                                if (!context.mounted) return;
                                _editingInmateDocId = null;
                                Navigator.of(sheetContext).pop();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                duration: const Duration(seconds: 8),
                                    content: Text(
                                      isEditing
                                          ? 'Prisoner details updated for $inmateNo.'
                                          : 'Prisoner $fullName ($inmateNo) registered.',
                                    ),
                                    backgroundColor: Colors.green,
                                  ),
                                );
                              } catch (e) {
                                if (!context.mounted) return;
                                setModalState(() => isSaving = false);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                duration: const Duration(seconds: 8),
                                    content: Text('Save failed: $e'),
                                    backgroundColor: Colors.red,
                                  ),
                                );
                              }
                            },
                            icon: const Icon(Icons.save),
                            label: Text(
                              isEditing
                                  ? 'SAVE CHANGES'
                                  : 'REGISTER PRISONER',
                            ),
                          ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    inmateNoController.dispose();
    accountNoController.dispose();
    fullNameController.dispose();
    ageController.dispose();
    offenceController.dispose();
    originController.dispose();
    nextOfKinController.dispose();
    relativeContactController.dispose();
    signatureController.dispose();
  }

  Future<void> _openCanteenItemForm({
    DocumentSnapshot? existingDoc,
    Map<String, dynamic>? initialCatalogItem,
  }) async {
    final existing = existingDoc != null
        ? _docMap(existingDoc)
        : (initialCatalogItem ?? <String, dynamic>{});
    final isEditingDoc = existingDoc != null;

    final nameCtrl = TextEditingController(
      text: (existing['name'] ?? '').toString(),
    );
    final priceCtrl = TextEditingController(
      text: existing['price'] != null ? '${existing['price']}' : '',
    );
    String category =
        (existing['category'] ?? 'Food & Ingredients').toString();
    bool isAvailable = (existing['available'] ?? true) == true;
    bool isSaving = false;

    const categories = [
      'Food & Ingredients',
      'Personal Care',
      'Soaps & Cleaning',
      'Oral Care',
      'Clothing & Footwear',
      'Kitchenware & Household',
      'Stationery & Misc',
    ];

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                top: 20,
                left: 16,
                right: 16,
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    isEditingDoc
                        ? 'Edit Canteen Item'
                        : (initialCatalogItem != null
                            ? 'Customize Catalog Item'
                            : 'Add New Canteen Item'),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: _maroon,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Item Name *',
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: categories.contains(category)
                        ? category
                        : categories.first,
                    decoration: const InputDecoration(
                      labelText: 'Category',
                    ),
                    items: categories
                        .map(
                          (c) => DropdownMenuItem(value: c, child: Text(c)),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setModalState(() => category = val);
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: priceCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Price (UGX) *',
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    title: const Text('Available for Booking'),
                    value: isAvailable,
                    activeTrackColor: _maroon,
                    onChanged: (val) =>
                        setModalState(() => isAvailable = val),
                  ),
                  const SizedBox(height: 12),
                  isSaving
                      ? const Center(
                          child: CircularProgressIndicator(color: _maroon),
                        )
                      : ElevatedButton.icon(
                          onPressed: () async {
                            final name = nameCtrl.text.trim();
                            final price =
                                double.tryParse(priceCtrl.text.trim());
                            if (name.isEmpty ||
                                price == null ||
                                price <= 0) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Enter a valid item name and price.',
                                  ),
                                  backgroundColor: Colors.red,
                                ),
                              );
                              return;
                            }

                            setModalState(() => isSaving = true);
                            try {
                              final payload = <String, dynamic>{
                                'name': name,
                                'category': category,
                                'price': price,
                                'available': isAvailable,
                                'updatedAt': FieldValue.serverTimestamp(),
                              };
                              final col = FirebaseFirestore.instance
                                  .collection('canteen_items');
                              if (isEditingDoc) {
                                await col
                                    .doc(existingDoc.id)
                                    .update(payload);
                              } else {
                                await col.add({
                                  ...payload,
                                  'createdAt': FieldValue.serverTimestamp(),
                                });
                              }
                              if (!context.mounted) return;
                              Navigator.of(sheetCtx).pop();
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                duration: const Duration(seconds: 8),
                                  content: Text(
                                    isEditingDoc
                                        ? 'Updated item "$name".'
                                        : 'Saved item "$name".',
                                  ),
                                  backgroundColor: Colors.green,
                                ),
                              );
                            } catch (e) {
                              if (!context.mounted) return;
                              setModalState(() => isSaving = false);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                duration: const Duration(seconds: 8),
                                  content: Text('Item save failed: $e'),
                                  backgroundColor: Colors.red,
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.save),
                          label: Text(
                            isEditingDoc ? 'SAVE CHANGES' : 'SAVE ITEM',
                          ),
                        ),
                ],
              ),
            );
          },
        );
      },
    );

    nameCtrl.dispose();
    priceCtrl.dispose();
  }

  Widget _buildBookingsTab() {
    final bookingsStream = FirebaseFirestore.instance
        .collection('canteen_bookings')
        .orderBy('createdAt', descending: true)
        .snapshots();

    return StreamBuilder(
      stream: bookingsStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text('Error: ${snapshot.error}'));
        }
        if (!snapshot.hasData) {
          return const Center(
            child: CircularProgressIndicator(color: _maroon),
          );
        }

        final docs = (snapshot.data?.docs ?? const []).where((doc) {
          final data = _docMap(doc);
          return _matchesStation(data) && _matchesSearch(data, doc.id);
        }).toList();

        final totalBookings = docs.length;
        final fulfilledCount = docs
            .where((d) => _docMap(d)['fulfillmentStatus'] == 'DELIVERED')
            .length;
        final pendingCount = totalBookings - fulfilledCount;
        final totalVolume = docs.fold<double>(
          0.0,
          (runningTotal, d) =>
              runningTotal +
              (((_docMap(d)['totalAmount'] as num?)?.toDouble()) ?? 0.0),
        );

        return Column(
          children: [
            Container(
              width: double.infinity,
              color: _maroon,
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _buildStatColumn(
                    'Bookings',
                    '$totalBookings',
                    Colors.white,
                  ),
                  _buildStatColumn(
                    'Fulfilled',
                    '$fulfilledCount',
                    Colors.greenAccent.shade100,
                  ),
                  _buildStatColumn(
                    'Pending',
                    '$pendingCount',
                    Colors.amber.shade200,
                  ),
                  _buildStatColumn(
                    'Volume',
                    _formatUgx(totalVolume),
                    Colors.white,
                  ),
                ],
              ),
            ),
            Expanded(
              child: docs.isEmpty
                  ? const Center(child: Text('No matching bookings found.'))
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: docs.length,
                      itemBuilder: (context, index) {
                        final doc = docs[index];
                        final data = _docMap(doc);
                        final items = (data['items'] as List?) ?? const [];
                        final total =
                            ((data['totalAmount'] as num?)?.toDouble() ??
                                0.0);
                        final status = (data['fulfillmentStatus'] ?? 'BOOKED')
                            .toString();
                        final receiptRef = (data['receiptRef'] ??
                                PortalModels.generateReceiptRef(
                                  (data['inmateNo'] ?? doc.id).toString(),
                                ))
                            .toString();
                        final station = (data['prisonStation'] ??
                                'Luzira Upper Prison')
                            .toString();
                        final createdAtLabel =
                            PortalModels.formatTimestamp(data['createdAt']);

                        return Card(
                          elevation: 2,
                          margin: const EdgeInsets.only(bottom: 10),
                          child: ExpansionTile(
                            title: Text(
                              '${data['prisonerName'] ?? 'Unknown'} (${data['inmateNo'] ?? ''})',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: _maroon,
                              ),
                            ),
                            subtitle: Text(
                              '$receiptRef • ${_formatUgx(total)} • $status\n$station • $createdAtLabel',
                            ),
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  4,
                                  16,
                                  16,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Receipt / Ref: $receiptRef',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    Text('Station: $station'),
                                    Text('Recorded: $createdAtLabel'),
                                    const SizedBox(height: 8),
                                    const Text(
                                      'PURCHASER DETAILS',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: _maroon,
                                      ),
                                    ),
                                    Text(
                                      'Name: ${data['purchaserName'] ?? 'N/A'}',
                                    ),
                                    Text(
                                      'Phone: ${data['purchaserPhone'] ?? 'N/A'}',
                                    ),
                                    Text(
                                      'Gazetted Line: ${data['gazettedNumber'] ?? 'N/A'}',
                                    ),
                                    Text(
                                      'Payment Status: ${data['paymentStatus'] ?? 'PAID'}',
// Held refund button handled per booking row
                                    ),
                                    const SizedBox(height: 10),
                                    const Text(
                                      'PRISONER DETAILS',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: _maroon,
                                      ),
                                    ),
                                    Text(
                                      'Name: ${data['prisonerName'] ?? 'N/A'}',
                                    ),
                                    Text(
                                      'Inmate No: ${data['inmateNo'] ?? 'N/A'}',
                                    ),
                                    const SizedBox(height: 10),
                                    const Text(
                                      'BOOKED ITEMS',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: _maroon,
                                      ),
                                    ),
                                    ...items.map((entry) {
                                      final map =
                                          entry is Map ? entry : const {};
                                      final itemPrice =
                                          ((map['price'] as num?)
                                                  ?.toDouble() ??
                                              0.0);
                                      return Text(
                                        '• ${map['name'] ?? ''} x${map['qty'] ?? 1} (${_formatUgx(itemPrice)})',
                                      );
                                    }),
                                    const SizedBox(height: 10),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      children: [
                                        if (status == 'PENDING_VERIFICATION' ||
                                            status == 'BOOKED')
                                          ElevatedButton(
                                            onPressed: () =>
                                                _updateBookingStatus(
                                                  doc.id,
                                                  'APPROVED',
                                                ),
                                            child: const Text(
                                              'Verify & Approve',
                                            ),
                                          ),
                                        if (status == 'APPROVED')
                                          ElevatedButton(
                                            onPressed: () =>
                                                _updateBookingStatus(
                                                  doc.id,
                                                  'PACKED',
                                                ),
                                            child: const Text('Mark Packed'),
                                          ),
                                        if (status == 'PACKED' ||
                                            status == 'APPROVED')
                                          ElevatedButton(
                                            onPressed: () =>
                                                _updateBookingStatus(
                                                  doc.id,
                                                  'DELIVERED',
                                                ),
                                            child: const Text(
                                              'Mark Delivered',
                                            ),
                                          ),
                                        if (status != 'DELIVERED' &&
                                            status != 'REJECTED')
                                          OutlinedButton(
                                            onPressed: () =>
                                                _updateBookingStatus(
                                                  doc.id,
                                                  'REJECTED',
                                                ),
                                            child: const Text('Reject'),
),
if ((data['paymentStatus'] == 'HELD_FOR_REFUND' || data['refundHold'] == true || status == 'REJECTED') && data['paymentStatus'] != 'REFUNDED')
  ElevatedButton.icon(
    onPressed: () => _confirmBookingRefund(doc.id),
    icon: const Icon(Icons.currency_exchange, size: 16),
    label: const Text('Confirm Refund'),
  ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      'Fulfillment Status: $status',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildPrisonersTab() {
    final inmatesStream = FirebaseFirestore.instance
        .collection('inmates')
        .orderBy('inmateNo')
        .snapshots();

    return StreamBuilder(
      stream: inmatesStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text('Error: ${snapshot.error}'));
        }
        if (!snapshot.hasData) {
          return const Center(
            child: CircularProgressIndicator(color: _maroon),
          );
        }

        final docs = (snapshot.data?.docs ?? const []).where((doc) {
          final data = _docMap(doc);
          return _matchesStation(data) && _matchesSearch(data, doc.id);
        }).toList();

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Inmate Directory (${docs.length})',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: _maroon,
                      fontSize: 15,
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _openPrisonerForm(),
                    icon: const Icon(Icons.person_add),
                    label: const Text('Register Prisoner'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: docs.isEmpty
                  ? const Center(child: Text('No prisoners match filter.'))
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: docs.length,
                      itemBuilder: (context, index) {
                        final doc = docs[index];
                        final data = _docMap(doc);
                        final hasSig = (data['signatureBase64'] ?? '')
                            .toString()
                            .isNotEmpty;
                        final bioStatus = (data['thumbprintStatus'] ??
                                'OPTIONAL_HOOK_NO_HARDWARE')
                            .toString();
                        final station = (data['prisonStation'] ??
                                'Luzira Upper Prison')
                            .toString();
                        final accountNo =
                            (data['accountNo'] ?? '').toString();

                        return Card(
                          elevation: 2,
                          margin: const EdgeInsets.only(bottom: 10),
                          child: ListTile(
                            leading: _buildPrisonerAvatar(data),
                            title: Text(
                              '${data['fullName'] ?? 'Unknown'} (${data['inmateNo'] ?? doc.id})',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: _maroon,
                              ),
                            ),
                            subtitle: Text(
                              '$station${accountNo.isNotEmpty ? ' • $accountNo' : ''}\nOffence: ${data['offence'] ?? 'N/A'} • Sig: ${hasSig ? 'Yes' : 'No'} • Bio: $bioStatus',
                            ),
                            isThreeLine: true,
                            trailing: IconButton(
                              icon: const Icon(Icons.edit, color: _maroon),
                              tooltip: 'Edit Prisoner',
                              onPressed: () =>
                                  _openPrisonerForm(existingDoc: doc),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildUsersAndVisitorsTab() {
    final usersStream = FirebaseFirestore.instance
        .collection('users')
        .orderBy('fullName')
        .snapshots();

    return StreamBuilder(
      stream: usersStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text('Error: ${snapshot.error}'));
        }
        if (!snapshot.hasData) {
          return const Center(
            child: CircularProgressIndicator(color: _maroon),
          );
        }

        final docs = (snapshot.data?.docs ?? const []).where((doc) {
          final data = _docMap(doc);
          return _matchesSearch(data, doc.id);
        }).toList();

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Registered Users & Visitors (${docs.length})',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: _maroon,
                      fontSize: 15,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: docs.isEmpty
                  ? const Center(
                      child: Text('No registered users or visitors found.'),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: docs.length,
                      itemBuilder: (context, index) {
                        final data = _docMap(docs[index]);
                        final role =
                            (data['role'] ?? 'visitor').toString();
                        final photoB64 =
                            (data['photoBase64'] ?? '').toString();

                        return Card(
                          elevation: 2,
                          margin: const EdgeInsets.only(bottom: 10),
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundColor:
                                  _maroon.withValues(alpha: 0.12),
                              backgroundImage: photoB64.isNotEmpty
                                  ? MemoryImage(base64Decode(photoB64))
                                  : null,
                              child: photoB64.isEmpty
                                  ? const Icon(
                                      Icons.person,
                                      color: _maroon,
                                    )
                                  : null,
                            ),
                            title: Text(
                              (data['fullName'] ?? 'Unnamed User')
                                  .toString(),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: _maroon,
                              ),
                            ),
                            subtitle: Text(
                              'Role: $role • Phone: ${data['phoneNumber'] ?? 'N/A'}\nEmail: ${data['email'] ?? 'N/A'}',
                            ),
                            isThreeLine: true,
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildCanteenItemsTab() {
    final itemsStream = FirebaseFirestore.instance
        .collection('canteen_items')
        .orderBy('name')
        .snapshots();

    return StreamBuilder(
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

        final customDocs = snapshot.data!.docs.where((doc) {
          return _matchesSearch(_docMap(doc), doc.id);
        }).toList();

        final baselineItems = PrisonCanteenCatalog.where((item) {
          final q = _searchQuery.trim().toLowerCase();
          if (q.isEmpty) return true;
          return item['name'].toString().toLowerCase().contains(q) ||
              item['category'].toString().toLowerCase().contains(q);
        }).toList();

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Canteen Items (${customDocs.length} live • ${baselineItems.length} catalog)',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: _maroon,
                      fontSize: 14,
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _openCanteenItemForm(),
                    icon: const Icon(Icons.add),
                    label: const Text('Add Item'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  ...customDocs.map((doc) {
                    final data = _docMap(doc);
                    final price =
                        ((data['price'] as num?)?.toDouble() ?? 0.0);
                    final available = (data['available'] ?? true) == true;
                    return Card(
                      elevation: 2,
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        leading: const Icon(
                          Icons.storefront,
                          color: _maroon,
                        ),
                        title: Text(
                          (data['name'] ?? 'Item').toString(),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: _maroon,
                          ),
                        ),
                        subtitle: Text(
                          '${data['category'] ?? 'General'} • ${_formatUgx(price)} • ${available ? 'Available' : 'Unavailable'}',
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.edit, color: _maroon),
                          tooltip: 'Edit Item',
                          onPressed: () =>
                              _openCanteenItemForm(existingDoc: doc),
                        ),
                      ),
                    );
                  }),
                  if (baselineItems.isNotEmpty) ...[
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                        'Default Catalog Items (Tap Edit to save override)',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Colors.black54,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    ...baselineItems.map((item) {
                      final price =
                          ((item['price'] as num?)?.toDouble() ?? 0.0);
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: const Icon(
                            Icons.inventory_2_outlined,
                            color: Colors.black54,
                          ),
                          title: Text(item['name'].toString()),
                          subtitle: Text(
                            '${item['category']} • ${_formatUgx(price)}',
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.edit, color: _maroon),
                            tooltip: 'Edit Catalog Item',
                            onPressed: () => _openCanteenItemForm(
                              initialCatalogItem: item,
                            ),
                          ),
                        ),
                      );
                    }),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildSectionSelector() {
    const tabs = <MapEntry<int, String>>[
      MapEntry(0, 'Bookings'),
      MapEntry(1, 'Inmates'),
      MapEntry(2, 'Users & Visitors'),
      MapEntry(3, 'Canteen Items'),
      MapEntry(4, 'Ledger'),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: tabs.map((tab) {
          final idx = tab.key;
          final label = tab.value;
          return Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ChoiceChip(
              label: Text(label),
              selected: _selectedSection == idx,
              selectedColor: _maroon,
              labelStyle: TextStyle(
                color: _selectedSection == idx
                    ? Colors.white
                    : Colors.black87,
                fontWeight: FontWeight.bold,
                fontSize: 12,
              ),
              onSelected: (_) => setState(() => _selectedSection = idx),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildCurrentSection() {
    switch (_selectedSection) {
      case 1:
        return _buildPrisonersTab();
      case 2:
        return _buildUsersAndVisitorsTab();
      case 3:
        return _buildCanteenItemsTab();
      case 4:
        return _buildDeliveryLedgerSection();
      default:
        return _buildBookingsTab();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MasterPage(
      title: 'UPS Administration',
      subtitle: _selectedSection == 0
          ? 'BOOKINGS & FULFILLMENT'
          : _selectedSection == 1
              ? 'PRISONERS REGISTRY & DIRECTORY'
              : _selectedSection == 2
                  ? 'USERS & VISITORS'
                  : _selectedSection == 3
                      ? 'CANTEEN ITEMS & PRICING'
                      : 'DELIVERY & ACCOUNT LEDGER',
      activeNavIndex: _selectedSection,
      showSubBanner: false,
      navItems: [
        MasterNavItem(
          label: 'Bookings',
          icon: Icons.receipt_long,
          onTap: () => setState(() => _selectedSection = 0),
        ),
        MasterNavItem(
          label: 'Prisoners Registry',
          icon: Icons.people_alt,
          onTap: () => setState(() => _selectedSection = 1),
        ),
        MasterNavItem(
          label: 'Users & Visitors',
          icon: Icons.manage_accounts,
          onTap: () => setState(() => _selectedSection = 2),
        ),
        MasterNavItem(
          label: 'Canteen Items',
          icon: Icons.storefront,
          onTap: () => setState(() => _selectedSection = 3),
        ),
        MasterNavItem(
          label: 'Ledger',
          icon: Icons.account_balance_wallet,
          onTap: () => setState(() => _selectedSection = 4),
        ),
        MasterNavItem(
          label: 'Register Prisoner',
          icon: Icons.person_add,
          onTap: () => _openPrisonerForm(),
        ),
        MasterNavItem(
          label: 'Add Canteen Item',
          icon: Icons.add_box,
          onTap: () => _openCanteenItemForm(),
        ),
      ],
      body: Scaffold(
        appBar: AppBar(
          leading: BackNavHelper.leadingIconButton(context),
        title: const Text('UPS Administration'),
          actions: [
            BookingNotificationBell(
              stream: FirebaseFirestore.instance.collection('canteen_bookings').snapshots(),
              controller: _adminNotificationController,
              role: NotificationRole.admin,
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
              controller: _adminNotificationController,
              role: NotificationRole.admin,
            ),
            Container(
              width: double.infinity,
              color: _maroon,
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 10,
              ),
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
                  const Expanded(
                    child: Text(
                      'ADMINISTRATION — DIRECTORY, USERS & ITEMS',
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
                        hintText: 'Search name, ID, email, item, ref...',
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
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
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
            StreamBuilder(
              stream: FirebaseFirestore.instance
                  .collection('inmate_transactions')
                  .snapshots(),
              builder: (context, txSnap) {
                final txRows = (txSnap.data?.docs ?? const [])
                    .map((d) => Map<String, dynamic>.from(d.data()))
                    .toList();
                return Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  color: const Color(0xFFFFF5F7),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ElevatedButton.icon(
                        onPressed: txRows.isEmpty
                            ? null
                            : () => ExcelExporter.exportTransactionsCsv(
                                  rows: txRows,
                                  fileName: 'admin_transactions.csv',
                                ),
                        icon: const Icon(Icons.file_download, size: 18),
                        label: Text('Export Transactions (${txRows.length})'),
                      ),
                      OutlinedButton.icon(
                        onPressed: txRows.isEmpty
                            ? null
                            : () => ExcelExporter.exportStatementCsv(
                                  title: 'UPS Admin Financial Statement',
                                  rows: txRows,
                                  fileName: 'admin_financial_statement.csv',
                                ),
                        icon: const Icon(Icons.table_view, size: 18),
                        label: const Text('Export Statement'),
                      ),
                    ],
                  ),
                );
              },
            ),
            _buildSectionSelector(),
            Expanded(child: _buildCurrentSection()),
          ],
        ),
      ),
    );
  }

  Future<void> _recordDeliveryLedgerEntry(
    String bookingId,
    Map<String, dynamic> bookingData,
  ) async {
    final inmateNo =
        (bookingData['inmateNo'] ?? '').toString().trim().toUpperCase();
    final amount = ((bookingData['totalAmount'] as num?)?.toDouble() ?? 0.0);
    if (inmateNo.isEmpty || amount <= 0) return;

    final ledgerRef = FirebaseFirestore.instance
        .collection('inmate_transactions')
        .doc('booking_${bookingId}_delivered');

    await ledgerRef.set({
      'bookingId': bookingId,
      'receiptRef': (bookingData['receiptRef'] ?? bookingId).toString(),
      'inmateNo': inmateNo,
      'station': (bookingData['station'] ?? '').toString(),
      'type': 'CANTEEN_DELIVERY',
      'direction': 'DEBIT',
      'amount': amount,
      'paymentStatus': (bookingData['paymentStatus'] ?? 'VERIFIED').toString(),
      'items': bookingData['items'] ?? const [],
      'deliveredAt': FieldValue.serverTimestamp(),
      'createdAt': bookingData['createdAt'] ?? FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Widget _buildDeliveryLedgerSection() {
    final query = _ledgerSearchQuery.trim().toUpperCase();
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        TextField(
          decoration: const InputDecoration(
            labelText: 'Filter Ledger by Inmate No or Receipt Ref',
            prefixIcon: Icon(Icons.receipt_long),
            border: OutlineInputBorder(),
          ),
          onChanged: (value) => setState(() => _ledgerSearchQuery = value),
        ),
        const SizedBox(height: 12),
        StreamBuilder(
          stream: FirebaseFirestore.instance
              .collection('inmate_transactions')
              .limit(100)
              .snapshots(),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Text('Ledger error: ${snapshot.error}');
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final docs = (snapshot.data?.docs ?? const []).where((doc) {
              if (query.isEmpty) return true;
              final data = doc.data();
              final inmateNo = (data['inmateNo'] ?? '').toString().toUpperCase();
              final receiptRef =
                  (data['receiptRef'] ?? '').toString().toUpperCase();
              return inmateNo.contains(query) || receiptRef.contains(query);
            }).toList();

            if (docs.isEmpty) {
              return const Padding(
                padding: EdgeInsets.all(16),
                child: Text('No matching ledger entries found.'),
              );
            }

            return ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: docs.length,
              itemBuilder: (context, index) {
                final data = docs[index].data();
                final inmateNo = (data['inmateNo'] ?? '').toString();
                final receiptRef =
                    (data['receiptRef'] ?? docs[index].id).toString();
                final amount = ((data['amount'] as num?)?.toDouble() ?? 0.0);
                final type = (data['type'] ?? 'TRANSACTION').toString();
                final station = (data['station'] ?? '').toString();
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: const Icon(Icons.check_circle_outline),
                    title: Text('$inmateNo - $receiptRef'),
                    subtitle: Text(
                      station.isNotEmpty ? '$type - $station' : type,
                    ),
                    trailing: Text(
                      'UGX ${amount.toStringAsFixed(0)}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }
}
