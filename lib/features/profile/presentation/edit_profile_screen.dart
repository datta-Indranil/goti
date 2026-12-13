import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/design/text_field.dart';
import '../../../core/design/tokens.dart';
import '../../../core/design/widgets.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/router/app_gate.dart';
import '../../../core/validation/validators.dart';
import '../../auth/presentation/auth_layout.dart' show FormErrorText;
import '../application/profile_providers.dart';
import '../domain/profile.dart';
import 'profile_screen.dart' show ProfileAvatar;

class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _username = TextEditingController();
  final _city = TextEditingController();
  final _bio = TextEditingController();
  bool _initialised = false;

  bool get _canUseCamera =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _city.dispose();
    _bio.dispose();
    super.dispose();
  }

  void _fill(Profile p) {
    if (_initialised) return;
    _initialised = true;
    _name.text = p.displayName;
    _username.text = p.username ?? '';
    _city.text = p.city ?? '';
    _bio.text = p.bio ?? '';
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final ok = await ref
        .read(profileEditorProvider.notifier)
        .save(
          ProfileChanges(
            displayName: _name.text,
            username: _username.text,
            city: _city.text,
            bio: _bio.text,
          ),
        );
    if (ok && mounted) {
      showGotiSnackBar(context, 'Profile saved.');
      context.go(Routes.profile);
    }
  }

  Future<void> _pickPhoto(Profile current, ImageSource source) async {
    final XFile? file;
    try {
      file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 85,
      );
    } on Exception {
      if (mounted) {
        showGotiSnackBar(context, 'GOTI could not open your photos.');
      }
      return;
    }
    if (file == null) return; // cancelled
    final bytes = await file.readAsBytes();
    final name = file.name;
    final dot = name.lastIndexOf('.');
    final ext = dot >= 0 ? name.substring(dot + 1) : 'jpg';
    final ok = await ref
        .read(profileEditorProvider.notifier)
        .uploadAvatar(bytes, ext, previousPath: current.avatarPath);
    if (ok && mounted) showGotiSnackBar(context, 'Photo updated.');
  }

  Future<void> _choosePhotoSource(Profile current) async {
    if (!_canUseCamera) return _pickPhoto(current, ImageSource.gallery);
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from library'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
          ],
        ),
      ),
    );
    if (source != null) await _pickPhoto(current, source);
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(myProfileProvider).value;
    final editor = ref.watch(profileEditorProvider);
    final busy = editor.isLoading;
    final error = editor.hasError ? failureMessage(editor.error) : null;

    if (profile == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Edit profile')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    _fill(profile);
    final avatarUrl = ref
        .watch(profileRepositoryProvider)
        .avatarUrl(profile.avatarPath);

    return Scaffold(
      appBar: AppBar(title: const Text('Edit profile')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(GotiSpace.lg),
        child: ReadableWidth(
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Column(
                    children: [
                      ProfileAvatar(
                        initials: profile.initials,
                        imageUrl: avatarUrl,
                        size: 96,
                      ),
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => _choosePhotoSource(profile),
                        child: const Text('Change photo'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: GotiSpace.lg),
                GotiTextField(
                  controller: _name,
                  label: 'Name',
                  validator: Validators.displayName,
                  maxLength: 60,
                ),
                GotiTextField(
                  controller: _username,
                  label: 'Username (optional)',
                  hint: 'lowercase letters, numbers, _',
                  validator: Validators.username,
                  maxLength: 30,
                ),
                GotiTextField(
                  controller: _city,
                  label: 'City (optional)',
                  validator: (v) => Validators.maxLength(v, 80),
                  maxLength: 80,
                ),
                GotiTextField(
                  controller: _bio,
                  label: 'Bio (optional)',
                  validator: (v) => Validators.maxLength(v, 300),
                  maxLines: 4,
                  maxLength: 300,
                ),
                FormErrorText(error),
                PrimaryButton(label: 'Save', loading: busy, onPressed: _save),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
