import 'package:flutter/material.dart';

class MasterPage extends StatelessWidget {
  static const Color maroon = Color(0xFF7A001E);

  final String title;
  final String subtitle;
  final Widget body;
  final List<Widget>? actions;
  final Widget? drawer;
  final Widget? floatingActionButton;

  const MasterPage({
    super.key,
    required this.title,
    required this.body,
    this.subtitle = 'UGANDA PRISONS SERVICE • FINANCIAL & CANTEEN PORTAL',
    this.actions,
    this.drawer,
    this.floatingActionButton,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: actions,
      ),
      drawer: drawer,
      floatingActionButton: floatingActionButton,
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: maroon,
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
                    errorBuilder: (_, _, __) => const Icon(
                      Icons.shield,
                      color: maroon,
                      size: 28,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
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
              ],
            ),
          ),
          Expanded(child: body),
        ],
      ),
    );
  }
}

