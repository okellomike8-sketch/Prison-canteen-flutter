import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

enum NotificationRole { visitor, canteenManager, admin }

class BookingNotificationItem {
  final String key;
  final String bookingId;
  final String title;
  final String message;
  final String badgeText;
  final Color accentColor;
  final DateTime timestamp;

  const BookingNotificationItem({
    required this.key,
    required this.bookingId,
    required this.title,
    required this.message,
    required this.badgeText,
    required this.accentColor,
    required this.timestamp,
  });
}

class BookingNotificationController extends ChangeNotifier {
  final Set<String> _readKeys = <String>{};
  String? _dismissedBannerKey;

  int unreadCount(List<BookingNotificationItem> items) =>
      items.where((item) => !_readKeys.contains(item.key)).length;

  BookingNotificationItem? activeBannerItem(List<BookingNotificationItem> items) {
    if (items.isEmpty) return null;
    final latest = items.first;
    if (_dismissedBannerKey == latest.key || _readKeys.contains(latest.key)) {
      return null;
    }
    return latest;
  }

  void markRead(String key) {
    if (_readKeys.add(key)) {
      notifyListeners();
    }
  }

  void markAllRead(Iterable<BookingNotificationItem> items) {
    bool changed = false;
    for (final item in items) {
      if (_readKeys.add(item.key)) {
        changed = true;
      }
    }
    if (changed) {
      notifyListeners();
    }
  }

  void dismissBanner(String key) {
    if (_dismissedBannerKey != key) {
      _dismissedBannerKey = key;
      notifyListeners();
    }
  }
}

class BookingNotificationBell extends StatelessWidget {
  final Stream<QuerySnapshot<Map<String, dynamic>>> stream;
  final BookingNotificationController controller;
  final NotificationRole role;
  final Color iconColor;
  final Color badgeColor;

  const BookingNotificationBell({
    super.key,
    required this.stream,
    required this.controller,
    required this.role,
    this.iconColor = Colors.white,
    this.badgeColor = const Color(0xFFD97706),
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: stream,
          builder: (context, snapshot) {
            final items = snapshot.hasData
                ? buildBookingNotifications(snapshot.data!.docs, role)
                : const <BookingNotificationItem>[];
            final unread = controller.unreadCount(items);

            return IconButton(
              tooltip: 'Notifications',
              onPressed: () => _openMessagesSheet(context, items),
              icon: Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(Icons.notifications_outlined, color: iconColor),
                  if (unread > 0)
                    Positioned(
                      right: -4,
                      top: -4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: badgeColor,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                        child: Text(
                          unread > 99 ? '99+' : '',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _openMessagesSheet(
    BuildContext context,
    List<BookingNotificationItem> items,
  ) {
    final timeFormat = DateFormat('dd MMM, HH:mm');
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const Icon(Icons.notifications_active_outlined),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Transaction & Refund Updates',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                    ),
                    if (items.isNotEmpty)
                      TextButton(
                        onPressed: () => controller.markAllRead(items),
                        child: const Text('Mark all read'),
                      ),
                  ],
                ),
                const Divider(),
                if (items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 28),
                    child: Text('No status or refund notifications yet.'),
                  )
                else
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.of(sheetContext).size.height * 0.55,
                    ),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, index) {
                        final item = items[index];
                        final isUnread = !controller._readKeys.contains(item.key);
                        return InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => controller.markRead(item.key),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: isUnread
                                  ? item.accentColor.withValues(alpha: 0.10)
                                  : Colors.black.withValues(alpha: 0.03),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isUnread
                                    ? item.accentColor.withValues(alpha: 0.45)
                                    : Colors.black12,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: item.accentColor,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        item.badgeText,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        item.title,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      timeFormat.format(item.timestamp),
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Colors.black54,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  item.message,
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class BookingStatusBanner extends StatelessWidget {
  final Stream<QuerySnapshot<Map<String, dynamic>>> stream;
  final BookingNotificationController controller;
  final NotificationRole role;
  final VoidCallback? onOpenMessages;

  const BookingStatusBanner({
    super.key,
    required this.stream,
    required this.controller,
    required this.role,
    this.onOpenMessages,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: stream,
          builder: (context, snapshot) {
            if (!snapshot.hasData) return const SizedBox.shrink();
            final items = buildBookingNotifications(snapshot.data!.docs, role);
            final banner = controller.activeBannerItem(items);
            if (banner == null) return const SizedBox.shrink();

            return Container(
              margin: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: banner.accentColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: banner.accentColor),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.campaign_outlined, color: banner.accentColor),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${banner.badgeText} • ${banner.title}',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: banner.accentColor,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          banner.message,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  if (onOpenMessages != null)
                    TextButton(
                      onPressed: () {
                        controller.markRead(banner.key);
                        onOpenMessages!();
                      },
                      child: const Text('Messages'),
                    ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => controller.dismissBanner(banner.key),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

List<BookingNotificationItem> buildBookingNotifications(
  List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  NotificationRole role,
) {
  final numFormat = NumberFormat('#,##0', 'en_US');
  final items = <BookingNotificationItem>[];

  for (final doc in docs) {
    final data = doc.data();
    final fulfillment = (data['fulfillmentStatus'] ?? 'PENDING_VERIFICATION').toString();
    final payment = (data['paymentStatus'] ?? 'PENDING_VERIFICATION').toString();
    final prisoner = (data['prisonerName'] ?? 'Inmate').toString();
    final inmateNo = (data['inmateNumber'] ?? '').toString();
    final amountNum = (data['totalAmount'] as num?) ?? 0;
    final amountText = 'UGX ${numFormat.format(amountNum)}';
    final reason = (data['rejectionReason'] ?? 'Rejected by reviewer').toString();
    final phone = (data['momoPhone'] ?? data['purchaserPhone'] ?? 'visitor account').toString();

    final tsField = data['updatedAt'] ?? data['deliveredAt'] ?? data['refundedAt'];
    final DateTime ts = tsField is Timestamp ? tsField.toDate() : DateTime.now();

    final subject = inmateNo.isNotEmpty ? '$prisoner ($inmateNo)' : prisoner;
    final key = '${doc.id}_${fulfillment}_$payment';

    String badgeText = fulfillment;
    String message = 'Booking for $subject ($amountText) is now $fulfillment.';
    Color accent = const Color(0xFF2563EB);

    if (payment == 'REFUNDED') {
      badgeText = 'REFUNDED';
      accent = const Color(0xFF059669);
      message = role == NotificationRole.visitor
          ? 'Refund confirmed by admin! $amountText for $subject has bounced back to $phone.'
          : 'Refund completed ($amountText) for $subject to $phone.';
    } else if (fulfillment == 'REJECTED' || payment == 'HELD_FOR_REFUND') {
      badgeText = 'REJECTED • HELD';
      accent = const Color(0xFFDC2626);
      message = role == NotificationRole.admin
          ? 'Rejected booking for $subject ($amountText): kept aside pending admin refund confirmation. Reason: $reason.'
          : 'Booking for $subject ($amountText) was rejected ($reason). Funds are kept aside pending admin refund confirmation.';
    } else if (fulfillment == 'DELIVERED') {
      badgeText = 'DELIVERED';
      accent = const Color(0xFF16A34A);
      message = 'Delivered! Items ($amountText) for $subject have been completed.';
    } else if (fulfillment == 'PROCESSING' || fulfillment == 'APPROVED') {
      badgeText = 'PROCESSING';
      accent = const Color(0xFFD97706);
      message = 'Booking for $subject ($amountText) is being processed.';
    } else {
      badgeText = 'PENDING';
      accent = const Color(0xFF6B7280);
      message = 'Booking for $subject ($amountText) is awaiting verification.';
    }

    items.add(
      BookingNotificationItem(
        key: key,
        bookingId: doc.id,
        title: subject,
        message: message,
        badgeText: badgeText,
        accentColor: accent,
        timestamp: ts,
      ),
    );
  }

  items.sort((a, b) => b.timestamp.compareTo(a.timestamp));
  return items;
}