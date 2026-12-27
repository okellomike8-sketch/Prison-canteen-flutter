import 'package:flutter/material.dart';

class MasterNavItem {
  final String label;
  final IconData icon;
  final String? badgeText;
  final VoidCallback onTap;

  const MasterNavItem({
    required this.label,
    required this.icon,
    required this.onTap,
    this.badgeText,
  });
}

class MasterPage extends StatelessWidget {
  static const Color maroon = Color(0xFF7A001E);
  static const Color softRose = Color(0xFFFFF5F7);

  final String title;
  final String subtitle;
  final Widget body;
  final List<MasterNavItem> navItems;
  final int activeNavIndex;
  final List<Widget>? actions;
  final Widget? floatingActionButton;
  final bool showSubBanner;

  const MasterPage({
    super.key,
    required this.title,
    required this.body,
    required this.navItems,
    this.activeNavIndex = 0,
    this.subtitle = 'UGANDA PRISONS SERVICE • CANTEEN & FINANCIAL PORTAL',
    this.actions,
    this.floatingActionButton,
    this.showSubBanner = true,
  });

  Widget _buildVerticalMenu(BuildContext context, {bool isDrawer = false}) {
    return Container(
      width: 245,
      color: const Color(0xFFFAF6F7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
            color: maroon,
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
                    height: 32,
                    width: 32,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const Icon(
                      Icons.shield,
                      color: maroon,
                      size: 24,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'FUNCTIONS',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.8,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: navItems.length,
              itemBuilder: (context, index) {
                final item = navItems[index];
                final selected = index == activeNavIndex;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  child: Material(
                    color: selected ? maroon : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () {
                        if (isDrawer) {
                          Navigator.of(context).pop();
                        }
                        item.onTap();
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 11,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              item.icon,
                              size: 20,
                              color: selected ? Colors.white : maroon,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                item.label,
                                style: TextStyle(
                                  color: selected ? Colors.white : Colors.black87,
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                            if (item.badgeText != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? Colors.white.withValues(alpha: 0.22)
                                      : softRose,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  item.badgeText!,
                                  style: TextStyle(
                                    color: selected ? Colors.white : maroon,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width >= 768;

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: actions,
      ),
      drawer: isWide ? null : Drawer(child: _buildVerticalMenu(context, isDrawer: true)),
      floatingActionButton: floatingActionButton,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isWide) _buildVerticalMenu(context),
          if (isWide) const VerticalDivider(width: 1, thickness: 1),
          Expanded(
            child: Column(
              children: [
                if (showSubBanner)
                  Container(
                    width: double.infinity,
                    color: maroon,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title.toUpperCase(),
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          subtitle,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                Expanded(child: body),
              ],
            ),
          ),
        ],
      ),
    );
  }
}