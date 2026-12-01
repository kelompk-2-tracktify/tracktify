import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:tracktify/app/theme.dart';
import 'package:tracktify/core/widgets/primary_button.dart';
import 'package:tracktify/features/auth/auth_repository.dart';
import 'package:tracktify/features/profile/profile_providers.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final _nameCtrl = TextEditingController();
  final _nameFocus = FocusNode();
  bool _nameLoaded = false;
  bool _busy = false;
  bool _editing = false; // nama dan foto hanya bisa diubah saat true

  @override
  void dispose() {
    _nameCtrl.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  bool _hasProvider(User? user, String provider) =>
      user?.identities?.any((i) => i.provider == provider) ?? false;

  String? _identityEmail(User? user, String provider) {
    final list = user?.identities?.where((i) => i.provider == provider);
    if (list == null || list.isEmpty) return null;
    return list.first.identityData?['email'] as String?;
  }

  Future<void> _linkGoogle() async {
    try {
      await ref.read(authRepositoryProvider).linkGoogle();
      try {
        await Supabase.instance.client.auth.refreshSession();
      } catch (_) {}
    } on AuthFailure catch (e) {
      if (mounted) _snack(e.message);
    }
  }

  void _startEdit() {
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _nameFocus.requestFocus();
    });
  }

  void _cancelEdit(String originalName) {
    FocusScope.of(context).unfocus();
    setState(() {
      _nameCtrl.text = originalName;
      _editing = false;
    });
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();

    if (name.isEmpty) {
      _snack('Nama tidak boleh kosong');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _busy = true);

    final error =
    await ref.read(profileProvider.notifier).saveName(name);

    if (!mounted) return;

    setState(() {
      _busy = false;
      if (error == null) {
        _editing = false;
      }
    });

    _snack(error ?? 'Perubahan disimpan');
  }

  Future<void> _pickPhoto() async {
    if (!_editing) return;

    final hasPhoto =
        ref.read(profileProvider).value?.avatarUrl != null;

    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading:
              const Icon(Icons.photo_library_outlined),
              title: const Text('Pilih dari galeri'),
              onTap: () => Navigator.pop(ctx, 'gallery'),
            ),
            ListTile(
              leading:
              const Icon(Icons.photo_camera_outlined),
              title: const Text('Ambil foto'),
              onTap: () => Navigator.pop(ctx, 'camera'),
            ),
            if (hasPhoto)
              ListTile(
                leading: const Icon(
                  Icons.delete_outline,
                  color: Colors.red,
                ),
                title: const Text(
                  'Hapus foto',
                  style: TextStyle(color: Colors.red),
                ),
                onTap: () => Navigator.pop(ctx, 'remove'),
              ),
          ],
        ),
      ),
    );

    if (choice == null || !mounted) return;

    if (choice == 'remove') {
      setState(() => _busy = true);

      final error =
      await ref.read(profileProvider.notifier).removeAvatar();

      if (!mounted) return;

      setState(() => _busy = false);

      if (error != null) _snack(error);

      return;
    }

    try {
      final picked = await ImagePicker().pickImage(
        source: choice == 'camera'
            ? ImageSource.camera
            : ImageSource.gallery,
        maxWidth: 800,
        imageQuality: 85,
      );

      if (picked == null) return;

      final bytes = await picked.readAsBytes();

      var ext =
      picked.name.split('.').last.toLowerCase();

      if (!const {
        'jpg',
        'jpeg',
        'png',
        'webp'
      }.contains(ext)) {
        ext = 'jpg';
      }

      if (!mounted) return;

      setState(() => _busy = true);

      final error = await ref
          .read(profileProvider.notifier)
          .uploadAvatar(bytes, ext);

      if (!mounted) return;

      setState(() => _busy = false);

      _snack(error ?? 'Foto diperbarui');
    } on PlatformException catch (e) {
      if (!mounted) return;

      setState(() => _busy = false);

      _snack(
        e.code == 'camera_access_denied'
            ? 'Izin kamera ditolak. Aktifkan lewat Pengaturan HP.'
            : 'Gagal mengambil foto',
      );
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        _snack('Gagal mengambil foto');
      }
    }
  }

  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Keluar dari akun?'),
        content:
        const Text('Kamu perlu login lagi untuk masuk.'),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.pop(ctx, true),
            child: const Text(
              'Keluar',
              style: TextStyle(
                color: Color(0xFFB3261E),
              ),
            ),
          ),
        ],
      ),
    );

    if (ok != true || !mounted) return;

    try {
      // Router otomatis pindah ke /landing setelah sesi berakhir
      await ref
          .read(authRepositoryProvider)
          .signOut();
    } catch (e) {
      if (mounted) {
        _snack('Gagal keluar, coba lagi');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(profileProvider);
    final p = async.value;

    // Status akun Google diambil dari data pengguna di Supabase Auth
    final authUser =
        ref.watch(currentUserProvider).value ??
            Supabase.instance.client.auth.currentUser;

    final googleLinked =
    _hasProvider(authUser, 'google');

    ref.listen(currentUserProvider, (prev, next) {
      final was =
      _hasProvider(prev?.value, 'google');

      final now =
      _hasProvider(next.value, 'google');

      if (!was && now) {
        _snack(
          'Akun Google berhasil ditautkan',
        );
      }
    });

    if (p == null) {
      return Scaffold(
        backgroundColor: Colors.white,
        body: Center(
          child: async.hasError
              ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Gagal memuat profil',
              ),
              TextButton(
                onPressed: () =>
                    ref.invalidate(profileProvider),
                child: const Text(
                  'Coba lagi',
                ),
              ),
            ],
          )
              : const CircularProgressIndicator(),
        ),
      );
    }

    // Isi kolom nama sekali, saat data pertama tiba
    if (!_nameLoaded) {
      _nameCtrl.text = p.name;
      _nameLoaded = true;
    }

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            20,
            16,
            20,
            24,
          ),
          children: [
            // Judul Profile
            const Text(
              'Profile',
              style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w800,
              ),
            ),

            const SizedBox(height: 16),

            // Kartu avatar + nama + email + Edit
            _Box(
              child: Row(
                crossAxisAlignment:
                CrossAxisAlignment.center,
                children: [
                  GestureDetector(
                    onTap:
                    _editing ? _pickPhoto : null,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        CircleAvatar(
                          radius: 26,
                          backgroundColor:
                          const Color(0xFFDCE6FA),
                          backgroundImage:
                          p.avatarUrl != null
                              ? NetworkImage(
                            p.avatarUrl!,
                          )
                              : null,
                          child: p.avatarUrl == null
                              ? Text(
                            p.initials,
                            style:
                            const TextStyle(
                              fontSize: 18,
                              fontWeight:
                              FontWeight.w700,
                              color:
                              AppColors.navy,
                            ),
                          )
                              : null,
                        ),

                        // Ikon kamera hanya muncul saat mode edit
                        if (_editing)
                          Positioned(
                            right: -2,
                            bottom: -2,
                            child: Container(
                              padding:
                              const EdgeInsets.all(4),
                              decoration:
                              BoxDecoration(
                                color:
                                AppColors.navy,
                                shape:
                                BoxShape.circle,
                                border:
                                Border.all(
                                  color:
                                  Colors.white,
                                  width: 2,
                                ),
                              ),
                              child:
                              const Icon(
                                Icons.camera_alt,
                                size: 11,
                                color:
                                Colors.white,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),

                  const SizedBox(width: 12),

                  // Nama + Email
                  Expanded(
                    child: Column(
                      crossAxisAlignment:
                      CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.name,
                          maxLines: 1,
                          overflow:
                          TextOverflow.ellipsis,
                          style:
                          const TextStyle(
                            fontSize: 15,
                            fontWeight:
                            FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          p.email,
                          maxLines: 1,
                          overflow:
                          TextOverflow.ellipsis,
                          style:
                          const TextStyle(
                            fontSize: 12,
                            color:
                            Color(0xFF6B7686),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Tombol Edit di dalam kartu profil
                  if (!_editing)
                    Padding(
                      padding:
                      const EdgeInsets.only(
                        left: 8,
                      ),
                      child:
                      TextButton.icon(
                        onPressed: _startEdit,
                        style:
                        TextButton.styleFrom(
                          foregroundColor:
                          const Color(
                              0xFF0A3B7A),
                          padding:
                          const EdgeInsets
                              .symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          minimumSize:
                          Size.zero,
                          tapTargetSize:
                          MaterialTapTargetSize
                              .shrinkWrap,
                        ),
                        icon: const Icon(
                          Icons.edit_outlined,
                          size: 17,
                          color:
                          Color(0xFF0A3B7A),
                        ),
                        label: const Text(
                          'Edit',
                          style:
                          TextStyle(
                            fontSize: 13,
                            fontWeight:
                            FontWeight.w700,
                            color:
                            Color(0xFF0A3B7A),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),

            const SizedBox(height: 16),

            // Name dan Email
            _Box(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  // NAME
                  Padding(
                    padding:
                    const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment:
                      CrossAxisAlignment.start,
                      children: [
                        const _FieldLabel(
                            'NAME'),

                        TextField(
                          controller:
                          _nameCtrl,
                          focusNode:
                          _nameFocus,
                          readOnly:
                          !_editing,
                          showCursor:
                          _editing,
                          enableInteractiveSelection:
                          _editing,
                          style:
                          const TextStyle(
                            fontSize: 15,
                            fontWeight:
                            FontWeight.w700,
                          ),
                          decoration:
                          InputDecoration(
                            isDense: true,
                            filled:
                            _editing,
                            fillColor:
                            const Color(
                                0xFFF4F7FB),
                            border:
                            InputBorder
                                .none,
                            enabledBorder:
                            InputBorder
                                .none,
                            focusedBorder:
                            InputBorder
                                .none,
                            contentPadding:
                            EdgeInsets
                                .symmetric(
                              horizontal:
                              _editing
                                  ? 8
                                  : 0,
                              vertical: 6,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const Divider(
                    height: 1,
                    color:
                    Color(0xFFE6ECF2),
                  ),

                  // EMAIL
                  Padding(
                    padding:
                    const EdgeInsets.all(14),
                    child: Align(
                      alignment:
                      Alignment.centerLeft,
                      child: Column(
                        crossAxisAlignment:
                        CrossAxisAlignment
                            .start,
                        children: [
                          const _FieldLabel(
                              'EMAIL'),

                          const SizedBox(
                              height: 4),

                          Text(
                            p.email,
                            style:
                            const TextStyle(
                              fontSize: 15,
                              fontWeight:
                              FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            // Connected Accounts
            const Text(
              'Connected Accounts',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),

            const SizedBox(height: 10),

            _Box(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  _AccountRow(
                    icon: const Text(
                      'G',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight:
                        FontWeight.w800,
                        color:
                        Color(0xFF4285F4),
                      ),
                    ),
                    title: 'Google',
                    subtitle:
                    googleLinked
                        ? _identityEmail(
                      authUser,
                      'google',
                    )
                        : null,
                    trailing: googleLinked
                        ? const _ConnectedBadge()
                        : TextButton(
                      onPressed:
                      _linkGoogle,
                      child:
                      const Text(
                        'Link',
                        style:
                        TextStyle(
                          fontWeight:
                          FontWeight
                              .w700,
                          color:
                          AppColors
                              .text,
                        ),
                      ),
                    ),
                  ),

                  const Divider(
                    height: 1,
                    color:
                    Color(0xFFE6ECF2),
                  ),

                  _AccountRow(
                    icon: const Icon(
                      Icons.mail_outline,
                      size: 20,
                    ),
                    title: 'Email',
                    subtitle: p.email,
                    trailing:
                    const _ConnectedBadge(),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            // Save dan Batal hanya muncul saat mode edit
            if (_editing) ...[
              PrimaryButton(
                label: _busy
                    ? 'Menyimpan...'
                    : 'Save Changes',
                onPressed:
                _busy ? () {} : _save,
              ),

              const SizedBox(height: 12),

              SizedBox(
                width: double.infinity,
                height: 50,
                child:
                OutlinedButton(
                  style:
                  OutlinedButton.styleFrom(
                    shape:
                    const StadiumBorder(),
                  ),
                  onPressed:
                  _busy
                      ? null
                      : () =>
                      _cancelEdit(
                        p.name,
                      ),
                  child:
                  const Text(
                    'Cancel',
                    style:
                    TextStyle(
                      fontWeight:
                      FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ] else
              SizedBox(
                width:
                double.infinity,
                height: 50,
                child:
                OutlinedButton.icon(
                  style:
                  OutlinedButton.styleFrom(
                    foregroundColor:
                    const Color(
                        0xFFB3261E),
                    side:
                    const BorderSide(
                      color:
                      Color(0xFFB3261E),
                    ),
                    shape:
                    const StadiumBorder(),
                  ),
                  onPressed: _logout,
                  icon: const Icon(
                    Icons.logout,
                    size: 18,
                  ),
                  label:
                  const Text(
                    'Logout',
                    style:
                    TextStyle(
                      fontWeight:
                      FontWeight.w700,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Box extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const _Box({
    required this.child,
    this.padding =
    const EdgeInsets.all(14),
  });

  @override
  Widget build(
      BuildContext context) =>
      Container(
        width: double.infinity,
        padding: padding,
        decoration:
        BoxDecoration(
          color: Colors.white,
          borderRadius:
          BorderRadius.circular(16),
          border:
          Border.all(
            color:
            AppColors.fieldBorder,
          ),
        ),
        child: child,
      );
}

class _FieldLabel
    extends StatelessWidget {
  final String text;

  const _FieldLabel(this.text);

  @override
  Widget build(
      BuildContext context) =>
      Text(
        text,
        style:
        const TextStyle(
          fontSize: 10,
          fontWeight:
          FontWeight.w700,
          letterSpacing: 0.8,
          color:
          Color(0xFF6B7686),
        ),
      );
}

class _AccountRow
    extends StatelessWidget {
  final Widget icon;
  final String title;
  final String? subtitle;
  final Widget trailing;

  const _AccountRow({
    required this.icon,
    required this.title,
    this.subtitle,
    required this.trailing,
  });

  @override
  Widget build(
      BuildContext context) =>
      Padding(
        padding:
        const EdgeInsets
            .symmetric(
          horizontal: 14,
          vertical: 10,
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              alignment:
              Alignment.center,
              decoration:
              BoxDecoration(
                color:
                const Color(
                    0xFFEFF3F7),
                borderRadius:
                BorderRadius
                    .circular(
                    10),
              ),
              child: icon,
            ),

            const SizedBox(
                width: 12),

            Expanded(
              child:
              Column(
                crossAxisAlignment:
                CrossAxisAlignment
                    .start,
                children: [
                  Text(
                    title,
                    style:
                    const TextStyle(
                      fontSize: 14,
                      fontWeight:
                      FontWeight
                          .w700,
                    ),
                  ),
                  if (subtitle !=
                      null)
                    Text(
                      subtitle!,
                      style:
                      const TextStyle(
                        fontSize: 11,
                        color:
                        Color(
                            0xFF6B7686),
                      ),
                    ),
                ],
              ),
            ),

            trailing,
          ],
        ),
      );
}

class _ConnectedBadge
    extends StatelessWidget {
  const _ConnectedBadge();

  @override
  Widget build(
      BuildContext context) =>
      Container(
        padding:
        const EdgeInsets
            .symmetric(
          horizontal: 10,
          vertical: 4,
        ),
        decoration:
        BoxDecoration(
          color:
          const Color(
              0xFFD9F5E3),
          borderRadius:
          BorderRadius.circular(
              12),
        ),
        child:
        const Text(
          'Connected',
          style:
          TextStyle(
            fontSize: 11,
            fontWeight:
            FontWeight.w700,
            color:
            Color(0xFF1B7A43),
          ),
        ),
      );
}