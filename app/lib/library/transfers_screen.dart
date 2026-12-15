import 'package:flutter/material.dart';

import '../ui/components.dart';
import '../ui/tokens.dart';

class TransfersScreen extends StatelessWidget {
  const TransfersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: OrbitColors.background,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: OrbitSpacing.six),
          children: const [
            PageTitle('Transfers'),
            OrbitEmptyState(
              icon: Icons.swap_vert,
              title: 'Nothing in transit',
              body: 'Imports run on this phone while the app is open. A '
                  'background transfer queue with progress and pause is next.',
            ),
          ],
        ),
      ),
    );
  }
}
