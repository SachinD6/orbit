import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../main.dart';
import '../ui/components.dart';
import '../ui/format.dart';
import '../ui/tokens.dart';
import '../vault/health_scan.dart';

class HealthScreen extends ConsumerStatefulWidget {
  const HealthScreen({super.key});

  @override
  ConsumerState<HealthScreen> createState() => _HealthScreenState();
}

class _HealthScreenState extends ConsumerState<HealthScreen> {
  HealthReport? _report;
  Map<String, String> _namesByVersion = const {};
  var _scanning = true;
  var _repairing = false;
  var _failed = false;

  @override
  void initState() {
    super.initState();
    _scan();
  }

  HealthScanner _scanner() {
    final session = ref.read(vaultSessionProvider);
    if (session == null) throw StateError('no vault session');
    Directory? vaultRoot;
    try {
      final support = ref.read(appDirectoryProvider);
      vaultRoot = Directory(
        p.join(support.path, 'orbit', session.vaultId),
      );
    } on Object {
      vaultRoot = null;
    }
    return HealthScanner(
      db: ref.read(databaseProvider),
      gateway: ref.read(telegramGatewayProvider),
      filewrapKey: session.filewrapKey,
      vaultRoot: vaultRoot,
    );
  }

  Future<void> _repair() async {
    if (_repairing || _scanning) return;
    setState(() => _repairing = true);
    try {
      final reports = await _scanner().repairAll();
      final repaired = reports.fold<int>(
        0,
        (sum, report) => sum + report.repairedPartNumbers.length,
      );
      await _scan();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            repaired == 0
                ? 'No parts could be repaired. Parity may be missing '
                      'or damaged.'
                : repaired == 1
                ? 'Repaired 1 part from parity.'
                : 'Repaired $repaired parts from parity.',
          ),
        ),
      );
    } on Object {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Repair could not finish. Try again.')),
      );
    } finally {
      if (mounted) setState(() => _repairing = false);
    }
  }

  Future<void> _scan() async {
    if (!_scanning) {
      setState(() {
        _scanning = true;
        _failed = false;
      });
    }
    try {
      final db = ref.read(databaseProvider);
      final report = await _scanner().scan();
      final entries = await db.allVersionsWithParts();
      final nodes = await db.allNodes();
      final nodeNames = {for (final node in nodes) node.id: node.name};
      final names = {
        for (final entry in entries)
          entry.version.id: nodeNames[entry.version.nodeId] ?? 'Unknown file',
      };
      if (!mounted) return;
      setState(() {
        _report = report;
        _namesByVersion = names;
        _scanning = false;
        _failed = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final report = _report;
    final total = report?.parts.length ?? 0;
    final verified = report?.verified ?? 0;
    final issues = report == null
        ? const <PartHealth>[]
        : [
            for (final part in report.parts)
              if (part.status != PartHealthStatus.verified) part,
          ];
    final fraction = total == 0 ? 0.0 : verified / total;
    final percent = total == 0 ? null : (fraction * 100).round();
    return Scaffold(
      backgroundColor: OrbitColors.background,
      appBar: AppBar(),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: OrbitSpacing.eight),
          children: [
            const PageTitle('Health'),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: OrbitSpacing.four,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(
                      OrbitSpacing.four,
                      OrbitSpacing.six,
                      OrbitSpacing.four,
                      OrbitSpacing.four,
                    ),
                    decoration: BoxDecoration(
                      gradient: OrbitColors.heroGradient,
                      borderRadius: BorderRadius.circular(OrbitRadii.xl),
                      border: Border.all(color: OrbitColors.heroBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: _HealthRing(
                            fraction: fraction,
                            percent: percent,
                          ),
                        ),
                        const SizedBox(height: OrbitSpacing.four),
                        Text(
                          _status(report),
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: OrbitSpacing.one),
                        Text(
                          _lastChecked(report),
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (_scanning) ...[
                          const SizedBox(height: OrbitSpacing.four),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(OrbitRadii.full),
                            child: const LinearProgressIndicator(minHeight: 3),
                          ),
                        ],
                        const SizedBox(height: OrbitSpacing.four),
                        Center(
                          child: OutlinedButton.icon(
                            key: const ValueKey('health-scan'),
                            onPressed: _scanning ? null : _scan,
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: Text(_scanning ? 'Scanning...' : 'Scan again'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: OrbitSpacing.four),
                  OrbitCard(
                    child: Column(
                      children: [
                        _CountRow(
                          label: 'Parts checked',
                          value: total,
                          icon: Icons.fact_check_outlined,
                          tint: OrbitColors.accent,
                        ),
                        const Divider(),
                        _CountRow(
                          label: 'Missing',
                          value: report?.missing ?? 0,
                          icon: Icons.error_outline_rounded,
                          tint: (report?.missing ?? 0) > 0
                              ? OrbitColors.danger
                              : OrbitColors.textSecondary,
                          color: (report?.missing ?? 0) > 0
                              ? OrbitColors.danger
                              : null,
                        ),
                        const Divider(),
                        _CountRow(
                          label: 'Unreadable',
                          value: report?.unreadable ?? 0,
                          icon: Icons.report_gmailerrorred_rounded,
                          tint: (report?.unreadable ?? 0) > 0
                              ? OrbitColors.warning
                              : OrbitColors.textSecondary,
                          color: (report?.unreadable ?? 0) > 0
                              ? OrbitColors.warning
                              : null,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (issues.isNotEmpty) ...[
              const SectionHeading('Issues'),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: OrbitSpacing.four,
                ),
                child: OrbitCard(
                  child: Column(
                    children: [
                      for (var i = 0; i < issues.length; i++) ...[
                        if (i > 0) const Divider(),
                        _IssueRow(
                          issue: issues[i],
                          fileName: _namesByVersion[issues[i].versionId] ??
                              'Unknown file',
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  OrbitSpacing.four,
                  OrbitSpacing.three,
                  OrbitSpacing.four,
                  0,
                ),
                child: Container(
                  padding: const EdgeInsets.all(OrbitSpacing.four),
                  decoration: BoxDecoration(
                    color: OrbitColors.warning.withOpacity(0.09),
                    borderRadius: BorderRadius.circular(OrbitRadii.large),
                    border: Border.all(
                      color: OrbitColors.warning.withOpacity(0.28),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Orbit stores parity for multi-part files. '
                        'Repair rebuilds a missing part from surviving '
                        'parts and parity. If parity is missing or too '
                        'many parts are gone, Orbit says so and changes '
                        'nothing.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: OrbitSpacing.three),
                      FilledButton.icon(
                        key: const ValueKey('health-repair'),
                        onPressed: _scanning || _repairing ? null : _repair,
                        icon: const Icon(Icons.build_outlined, size: 18),
                        label: Text(
                          _repairing ? 'Repairing...' : 'Repair missing parts',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _status(HealthReport? report) {
    if (_failed) return 'The scan could not finish. Try again.';
    if (_scanning) return 'Checking stored parts...';
    if (report == null) return 'Not checked yet.';
    if (report.parts.isEmpty) return 'Nothing to check yet.';
    if (report.healthy) return 'All checked parts are intact.';
    final count = report.missing + report.unreadable;
    return count == 1
        ? '1 part needs attention.'
        : '$count parts need attention.';
  }

  String _lastChecked(HealthReport? report) {
    if (report == null) {
      return _scanning ? 'Reading local ciphertext only.' : 'Not checked yet.';
    }
    if (report.parts.isEmpty) {
      return 'Import a file, then scan again.';
    }
    return 'Last checked ${formatCheckedAt(report.finishedAt)}';
  }
}

class _HealthRing extends StatelessWidget {
  const _HealthRing({required this.fraction, required this.percent});

  final double fraction;
  final int? percent;

  @override
  Widget build(BuildContext context) {
    final value = percent;
    return Semantics(
      label: value == null
          ? 'Vault health, no parts checked'
          : 'Vault health, $value percent verified',
      child: ExcludeSemantics(
        child: SizedBox(
          width: 184,
          height: 184,
          child: CustomPaint(
            key: const ValueKey('health-ring'),
            painter: _RingPainter(
              fraction: fraction,
              accent: OrbitColors.accent,
              accentAlt: OrbitColors.accentAlt,
              track: OrbitColors.isDark
                  ? Colors.white.withOpacity(0.14)
                  : Colors.white.withOpacity(0.8),
            ),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    value == null ? '—' : '$value%',
                    style: Theme.of(context).textTheme.displaySmall,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'verified',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.fraction,
    required this.accent,
    required this.accentAlt,
    required this.track,
  });

  final double fraction;
  final Color accent;
  final Color accentAlt;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 11.0;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = min(size.width, size.height) / 2 - stroke / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track;
    canvas.drawCircle(center, radius, trackPaint);
    if (fraction <= 0) return;
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        startAngle: 0,
        endAngle: 2 * pi,
        colors: [accent, accentAlt, accent],
        transform: const GradientRotation(-pi / 2),
      ).createShader(rect);
    canvas.drawArc(
      rect,
      -pi / 2,
      2 * pi * fraction.clamp(0.0, 1.0),
      false,
      arc,
    );
  }

  @override
  bool shouldRepaint(_RingPainter oldDelegate) =>
      oldDelegate.fraction != fraction ||
      oldDelegate.accent != accent ||
      oldDelegate.accentAlt != accentAlt ||
      oldDelegate.track != track;
}

class _CountRow extends StatelessWidget {
  const _CountRow({
    required this.label,
    required this.value,
    required this.icon,
    required this.tint,
    this.color,
  });

  final String label;
  final int value;
  final IconData icon;
  final Color tint;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: OrbitSpacing.three,
        vertical: OrbitSpacing.three,
      ),
      child: Row(
        children: [
          IconBadge(icon: icon, color: tint, size: 36),
          const SizedBox(width: OrbitSpacing.three),
          Expanded(
            child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
          ),
          Text(
            '$value',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: color ?? OrbitColors.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
          ),
        ],
      ),
    );
  }
}

class _IssueRow extends StatelessWidget {
  const _IssueRow({required this.issue, required this.fileName});

  final PartHealth issue;
  final String fileName;

  @override
  Widget build(BuildContext context) {
    final missing = issue.status == PartHealthStatus.missing;
    final color = missing ? OrbitColors.danger : OrbitColors.warning;
    final status = missing ? 'Missing' : 'Unreadable';
    final detail = issue.detail;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: OrbitSpacing.three,
        vertical: OrbitSpacing.three,
      ),
      child: Row(
        children: [
          IconBadge(
            icon: Icons.error_outline_rounded,
            color: color,
            size: 36,
          ),
          const SizedBox(width: OrbitSpacing.three),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 2),
                Text(
                  'Part ${issue.partNumber} · $status'
                  '${detail == null ? '' : ' · $detail'}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
