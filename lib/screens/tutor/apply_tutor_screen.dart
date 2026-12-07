import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:skillhive_core/skillhive_core.dart';

import '../../app/session.dart';
import '../../data/providers.dart';
import '../../models/models.dart';
import '../../widgets/common.dart';
import '../auth/auth_screens.dart';
import 'session_editor_screens.dart';

/// "Apply as tutor": headline, skills, categories and a few words about yourself. An admin
/// reviews it; you're told in the app when it's decided.
class ApplyTutorScreen extends ConsumerStatefulWidget {
  const ApplyTutorScreen({super.key});

  @override
  ConsumerState<ApplyTutorScreen> createState() => _ApplyTutorScreenState();
}

class _ApplyTutorScreenState extends ConsumerState<ApplyTutorScreen> {
  final _headline = TextEditingController();
  final _about = TextEditingController();
  List<String> _skills = [];
  final _categories = <String>{};
  String? _error;

  @override
  void dispose() {
    _headline.dispose();
    _about.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_categories.isEmpty) {
      setState(() => _error = 'Pick at least one category.');
      return;
    }
    setState(() => _error = null);
    try {
      final res = await ref.read(apiProvider).post(
        '/me/apply-tutor',
        body: {'headline': _headline.text.trim(), 'skills': _skills, 'categoryIds': _categories.toList(), 'about': _about.text.trim()},
      );
      ref.read(sessionProvider.notifier).setMe(Me.fromJson(res.obj('user')));
      if (!mounted) return;
      showMessage(context, 'Application sent! You’ll be told in the app when it’s reviewed.');
      context.go('/profile');
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.displayMessage);
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(categoriesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Become a tutor')),
      body: PageBody(
        maxWidth: 620,
        children: [
          const InfoStrip(
            icon: Icons.hive_rounded,
            text: 'Tutors open sessions, earn Honey for each seat and cash it out to GCash every Sunday.',
          ),
          const SizedBox(height: 16),
          if (_error != null) FormNotice(_error!),
          TextField(
            controller: _headline,
            maxLength: 120,
            decoration: const InputDecoration(labelText: 'Headline', hintText: 'e.g. 3rd-year BSIT, Python and web development'),
          ),
          const SizedBox(height: 4),
          SkillsField(skills: _skills, onChanged: (s) => setState(() => _skills = s)),
          const SizedBox(height: 16),
          Text('Categories you’ll teach', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 8),
          AsyncView(
            value: categories,
            onRetry: () => ref.invalidate(categoriesProvider),
            builder: (list) => Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in list)
                  FilterChip(
                    avatar: Icon(categoryIcon(c.icon), size: 18, color: c.color),
                    label: Text(c.name),
                    selected: _categories.contains(c.id),
                    onSelected: (on) => setState(() => on ? _categories.add(c.id) : _categories.remove(c.id)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _about,
            maxLines: 5,
            maxLength: 1000,
            decoration: const InputDecoration(labelText: 'About you', hintText: 'Your experience, grades, what you like teaching', alignLabelWithHint: true),
          ),
          const SizedBox(height: 16),
          SizedBox(height: 52, child: BusyButton(label: 'Send application', onPressed: _submit)),
          const SizedBox(height: 8),
          Text('Applications are usually reviewed within a few days.', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}
