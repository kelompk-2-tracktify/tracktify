import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tracktify/app/theme.dart';
import 'package:tracktify/features/join/project_people_providers.dart';

/// Bagian "Members Management" di Task Details.
class MembersManagementSection extends ConsumerWidget {
  final String projectId;
  final bool isAdmin;
  final String title;

  const MembersManagementSection({
    super.key,
    required this.projectId,
    this.isAdmin = false,
    this.title = 'Members Management',
  });

  Future<void> _confirmRemove(
      BuildContext context, WidgetRef ref, MemberRow m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus anggota?'),
        content: Text('${m.name} akan dikeluarkan dari project ini.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Hapus',
                  style: TextStyle(color: Color(0xFFB3261E)))),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    ref.read(projectPeopleProvider(projectId).notifier).removeMember(m.userId);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('${m.name} dihapus')));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final members = ref.watch(projectPeopleProvider(projectId)).members;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(title,
                style:
                const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const Spacer(),
            Text('${members.length} members',
                style: const TextStyle(fontSize: 12, color: Color(0xFF6B7686))),
          ],
        ),
        const SizedBox(height: 12),
        for (final m in members)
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
                        Text(m.name,
                            style: const TextStyle(
                                fontSize: 14, fontWeight: FontWeight.w700)),
                        Text(m.email,
                            style: const TextStyle(
                                fontSize: 11, color: Color(0xFF6B7686))),
                      ],
                    ),
                  ),
                  _RoleBadge(isAdmin: m.isAdmin),
                  if (isAdmin && !m.isAdmin && m.userId != dummyCurrentUserId)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => _confirmRemove(context, ref, m),
                        child: Container(
                          width: 32,
                          height: 32,
                          decoration: const BoxDecoration(
                              color: Color(0xFFFADADD), shape: BoxShape.circle),
                          child: const Icon(Icons.person_remove_outlined,
                              size: 16, color: Color(0xFFB3261E)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _RoleBadge extends StatelessWidget {
  final bool isAdmin;
  const _RoleBadge({required this.isAdmin});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    decoration: BoxDecoration(
      color: isAdmin ? const Color(0xFFDCE6FA) : const Color(0xFFEFF3F7),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(isAdmin ? 'Admin' : 'Member',
        style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: AppColors.navy)),
  );
}