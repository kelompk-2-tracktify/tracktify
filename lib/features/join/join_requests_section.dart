import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tracktify/app/theme.dart';
import 'package:tracktify/features/join/project_people_providers.dart';

/// Bagian "Join Requests" di Task Details Admin.
class JoinRequestsSection extends ConsumerWidget {
  final String projectId;
  const JoinRequestsSection({super.key, required this.projectId});

  void _snack(BuildContext context, String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requests = ref.watch(projectPeopleProvider(projectId)).requests;
    final notifier = ref.read(projectPeopleProvider(projectId).notifier);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text('Join Requests',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const Spacer(),
            if (requests.isNotEmpty)
              Container(
                padding:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFFDEFC3),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text('${requests.length} pending',
                    style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF8A5A00))),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (requests.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('Tidak ada request',
                style: TextStyle(fontSize: 12, color: Color(0xFF6B7686))),
          ),
        for (final r in requests)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.fieldBorder),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(r.name,
                            style: const TextStyle(
                                fontSize: 14, fontWeight: FontWeight.w700)),
                        Text('${r.email} \u00b7 ${r.code}',
                            style: const TextStyle(
                                fontSize: 11, color: Color(0xFF6B7686))),
                      ],
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      backgroundColor: const Color(0xFFEFF3F7),
                      foregroundColor: const Color(0xFF6B7686),
                      shape: const StadiumBorder(),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () {
                      notifier.decline(r.id);
                      _snack(context, 'Request ${r.name} ditolak');
                    },
                    child: const Text('Decline',
                        style: TextStyle(fontSize: 12)),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.navy,
                      shape: const StadiumBorder(),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () {
                      notifier.approve(r.id);
                      _snack(context, '${r.name} bergabung ke project');
                    },
                    child:
                    const Text('Approve', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}