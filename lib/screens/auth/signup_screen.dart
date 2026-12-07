import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/platform.dart';
import '../../app/session.dart';
import '../../widgets/common.dart';
import 'auth_screens.dart';

/// Sign-up in three steps: about you → your account → your school ID. An admin checks it
/// against the enrolment list; the account opens once approved.
class SignupScreen extends ConsumerStatefulWidget {
  const SignupScreen({super.key});

  @override
  ConsumerState<SignupScreen> createState() => _SignupScreenState();
}

class _SignupScreenState extends ConsumerState<SignupScreen> {
  int _step = 0;
  final _studentId = TextEditingController();
  final _fullName = TextEditingController();
  final _college = TextEditingController();
  final _course = TextEditingController();
  final _email = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _again = TextEditingController();
  final _referral = TextEditingController();
  int _year = 1;
  bool _wantsToTutor = false;
  PickedImage? _photo;
  String? _error;
  bool _done = false;

  @override
  void dispose() {
    for (final c in [_studentId, _fullName, _college, _course, _email, _username, _password, _again, _referral]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _checkStep() {
    if (_step == 0) {
      if (_studentId.text.trim().length < 3) return 'Enter your student ID as printed on your school ID.';
      if (_fullName.text.trim().length < 3) return 'Enter your full name.';
      if (_college.text.trim().length < 2) return 'Enter your college.';
      if (_course.text.trim().length < 2) return 'Enter your course.';
    }
    if (_step == 1) {
      if (!RegExp(r'^[a-z0-9][a-z0-9._]{1,28}[a-z0-9]$').hasMatch(_username.text.trim().toLowerCase())) {
        return 'Usernames use 3 to 30 letters, numbers, dots or underscores.';
      }
      final p = _password.text;
      if (p.length < 8 || !RegExp(r'[A-Za-z]').hasMatch(p) || !RegExp(r'\d').hasMatch(p)) {
        return 'Use at least 8 characters, with a letter and a number.';
      }
      if (p != _again.text) return 'The passwords don’t match.';
    }
    return null;
  }

  void _next() {
    final problem = _checkStep();
    setState(() => _error = problem);
    if (problem == null) setState(() => _step += 1);
  }

  Future<void> _pick({required bool camera}) async {
    try {
      final photo = await ref.read(imagesProvider).pick(camera: camera);
      if (photo != null) setState(() => _photo = photo);
    } catch (e) {
      if (mounted) showMessage(context, 'Couldn’t open the picture. Try another one.');
    }
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    try {
      await ref.read(apiProvider).upload(
        '/auth/register',
        fields: {
          'studentId': _studentId.text.trim(),
          'fullName': _fullName.text.trim(),
          'college': _college.text.trim(),
          'course': _course.text.trim(),
          'yearLevel': '$_year',
          'email': _email.text.trim(),
          'wantsToTutor': '$_wantsToTutor',
          'username': _username.text.trim().toLowerCase(),
          'password': _password.text,
          'referralCode': _referral.text.trim(),
        },
        fileField: _photo == null ? null : 'idPhoto',
        fileBytes: _photo?.bytes,
        filename: _photo?.name,
      );
      if (mounted) setState(() => _done = true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.displayMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_done) {
      return AuthFrame(
        title: 'You’re signed up!',
        subtitle: 'An admin checks your details against the enrolment list, usually within a day. '
            'You can log in once it’s approved.',
        children: [
          FilledButton(onPressed: () => context.go('/login'), child: const Text('Back to log in')),
          const SizedBox(height: 8),
          TextButton(onPressed: () => context.go('/signup/status'), child: const Text('Check my sign-up')),
        ],
      );
    }
    final steps = ['About you', 'Your account', 'Your school ID'];
    return AuthFrame(
      title: 'Create your account',
      subtitle: 'Step ${_step + 1} of 3 · ${steps[_step]}',
      showBack: true,
      children: [
        LinearProgressIndicator(value: (_step + 1) / 3, minHeight: 6, borderRadius: BorderRadius.circular(3)),
        const SizedBox(height: 20),
        if (_error != null) FormNotice(_error!),
        ...switch (_step) {
          0 => _aboutYou(),
          1 => _account(),
          _ => _schoolId(),
        },
        const SizedBox(height: 20),
        Row(
          children: [
            if (_step > 0)
              Expanded(
                child: OutlinedButton(onPressed: () => setState(() => _step -= 1), child: const Text('Back')),
              ),
            if (_step > 0) const SizedBox(width: 12),
            Expanded(
              child: _step < 2
                  ? FilledButton(key: const ValueKey('signup-next'), onPressed: _next, child: const Text('Next'))
                  : BusyButton(label: 'Send sign-up', onPressed: _submit),
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _aboutYou() => [
    TextField(
      controller: _studentId,
      textCapitalization: TextCapitalization.characters,
      decoration: const InputDecoration(labelText: 'Student ID', helperText: 'As printed on your school ID'),
    ),
    const SizedBox(height: 12),
    TextField(controller: _fullName, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Full name')),
    const SizedBox(height: 12),
    TextField(controller: _college, decoration: const InputDecoration(labelText: 'College', hintText: 'e.g. CCS')),
    const SizedBox(height: 12),
    TextField(controller: _course, decoration: const InputDecoration(labelText: 'Course', hintText: 'e.g. BSIT')),
    const SizedBox(height: 12),
    DropdownButtonFormField<int>(
      initialValue: _year,
      decoration: const InputDecoration(labelText: 'Year level'),
      items: [for (var y = 1; y <= 6; y++) DropdownMenuItem(value: y, child: Text(_yearName(y)))],
      onChanged: (v) => setState(() => _year = v ?? 1),
    ),
    const SizedBox(height: 12),
    TextField(
      controller: _email,
      keyboardType: TextInputType.emailAddress,
      decoration: const InputDecoration(labelText: 'Email (optional)'),
    ),
  ];

  List<Widget> _account() => [
    TextField(
      controller: _username,
      autofillHints: const [AutofillHints.newUsername],
      inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'\s'))],
      decoration: const InputDecoration(labelText: 'Username'),
    ),
    const SizedBox(height: 12),
    PasswordField(controller: _password, label: 'Password', helper: 'At least 8 characters, with a letter and a number'),
    const SizedBox(height: 12),
    PasswordField(controller: _again, label: 'Password again'),
    const SizedBox(height: 12),
    SwitchListTile(
      contentPadding: EdgeInsets.zero,
      value: _wantsToTutor,
      onChanged: (v) => setState(() => _wantsToTutor = v),
      title: const Text('I want to tutor too'),
      subtitle: const Text('Forager Bees teach and earn Honey they can cash out to GCash.'),
    ),
    const SizedBox(height: 4),
    TextField(
      controller: _referral,
      textCapitalization: TextCapitalization.characters,
      decoration: const InputDecoration(labelText: 'Referral code (optional)', helperText: 'From a friend who invited you'),
    ),
  ];

  List<Widget> _schoolId() {
    final photo = _photo;
    return [
      const InfoStrip(
        text: 'A photo of your school ID helps the admin approve you faster. It’s only used to check your sign-up.',
        icon: Icons.badge_rounded,
      ),
      const SizedBox(height: 16),
      AspectRatio(
        aspectRatio: 1.6,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: photo == null
              ? const Center(child: Icon(Icons.add_a_photo_rounded, size: 40, color: HiveColors.muted))
              : Image.memory(Uint8List.fromList(photo.bytes), fit: BoxFit.cover),
        ),
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.center,
        children: [
          if (Theme.of(context).platform == TargetPlatform.android)
            OutlinedButton.icon(onPressed: () => _pick(camera: true), icon: const Icon(Icons.photo_camera_rounded), label: const Text('Take a photo')),
          OutlinedButton.icon(
            onPressed: () => _pick(camera: false),
            icon: const Icon(Icons.image_rounded),
            label: Text(photo == null ? 'Choose a picture' : 'Choose another'),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        'You can also skip this; the admin may then take longer to approve you.',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ];
  }
}

String _yearName(int y) => switch (y) {
  1 => '1st year',
  2 => '2nd year',
  3 => '3rd year',
  _ => '${y}th year',
};

/// "Signed up already?": username + student ID → pending, approved or rejected (with the note).
class SignupStatusScreen extends ConsumerStatefulWidget {
  const SignupStatusScreen({super.key});

  @override
  ConsumerState<SignupStatusScreen> createState() => _SignupStatusScreenState();
}

class _SignupStatusScreenState extends ConsumerState<SignupStatusScreen> {
  final _username = TextEditingController();
  final _studentId = TextEditingController();
  Json? _result;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _studentId.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    setState(() {
      _error = null;
      _result = null;
    });
    try {
      final res = await ref.read(apiProvider).post(
        '/auth/registration-status',
        body: {'username': _username.text.trim(), 'studentId': _studentId.text.trim()},
      );
      if (mounted) setState(() => _result = res.obj('registration'));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.displayMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return AuthFrame(
      title: 'Check your sign-up',
      subtitle: 'Enter the username and student ID you signed up with.',
      showBack: true,
      children: [
        if (_error != null) FormNotice(_error!),
        if (r != null) _StatusResult(r),
        TextField(controller: _username, decoration: const InputDecoration(labelText: 'Username')),
        const SizedBox(height: 12),
        TextField(
          controller: _studentId,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(labelText: 'Student ID'),
          onSubmitted: (_) => _check(),
        ),
        const SizedBox(height: 20),
        SizedBox(height: 52, child: BusyButton(label: 'Check', onPressed: _check)),
      ],
    );
  }
}

class _StatusResult extends StatelessWidget {
  const _StatusResult(this.r);

  final Json r;

  @override
  Widget build(BuildContext context) {
    final status = r.str('status');
    final (text, error) = switch (status) {
      'approved' => ('Approved! You can log in now.', false),
      'rejected' => ('Not approved${r.optStr('note') != null ? ': ${r.optStr('note')}' : '.'} You can sign up again with the details fixed.', true),
      _ => ('Waiting for an admin to check it (sent ${HiveFormat.date(r.date('submittedAt'))}).', false),
    };
    return FormNotice(text, error: error);
  }
}
