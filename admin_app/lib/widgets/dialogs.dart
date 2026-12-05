import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:skillhive_core/skillhive_core.dart';

import 'common.dart';

void showInfo(BuildContext context, String message) {
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(message)));
}

void showProblem(BuildContext context, Object error) {
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(content: Text(messageOf(error)), backgroundColor: Theme.of(context).colorScheme.error),
  );
}

/// Runs an action and reports the result in a snack bar. Returns true when it worked.
Future<bool> runAction(BuildContext context, Future<void> Function() action, {String? done}) async {
  try {
    await action();
    if (context.mounted && done != null) showInfo(context, done);
    return true;
  } catch (e) {
    if (context.mounted) showProblem(context, e);
    return false;
  }
}

Future<bool> confirm(BuildContext context, {required String title, required String body, String action = 'Confirm', bool danger = false}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: Text(body)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: HiveColors.ember, foregroundColor: HiveColors.white) : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return ok ?? false;
}

// ---------------------------------------------------------------------------------------------
// Form dialogs

sealed class FieldSpec {
  const FieldSpec(this.key, this.label, {this.help});

  /// The JSON key it fills (and the path server validation errors use).
  final String key;
  final String label;
  final String? help;
}

class TextSpec extends FieldSpec {
  const TextSpec(super.key, super.label, {this.initial, this.required = false, this.lines = 1, this.maxLength, this.hint, super.help, this.obscure = false, this.nullIfEmpty = false});

  final String? initial;
  final bool required;
  final int lines;
  final int? maxLength;
  final String? hint;
  final bool obscure;

  /// Send null (clears the field on the server) instead of leaving it out.
  final bool nullIfEmpty;
}

class IntSpec extends FieldSpec {
  const IntSpec(super.key, super.label, {this.initial, this.required = false, this.min, this.max, this.allowNegative = false, super.help});

  final int? initial;
  final bool required;
  final int? min;
  final int? max;
  final bool allowNegative;
}

class ChoiceSpec<T> extends FieldSpec {
  const ChoiceSpec(super.key, super.label, {required this.options, required this.initial, super.help});

  final List<(T, String)> options;
  final T initial;
}

class SwitchSpec extends FieldSpec {
  const SwitchSpec(super.key, super.label, {this.initial = false, super.help});

  final bool initial;
}

/// A dialog built from [fields]. [onSubmit] runs with the values while the dialog shows a
/// spinner; a server error is shown in the dialog (by field when it names one), so the admin
/// can fix it and try again. Returns the values once [onSubmit] succeeded, or null if cancelled.
Future<Map<String, Object?>?> showFormDialog(
  BuildContext context, {
  required String title,
  String? intro,
  required List<FieldSpec> fields,
  String submit = 'Save',
  bool danger = false,
  required Future<void> Function(Map<String, Object?> values) onSubmit,
}) {
  return showDialog<Map<String, Object?>>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _FormDialog(title: title, intro: intro, fields: fields, submit: submit, danger: danger, onSubmit: onSubmit),
  );
}

class _FormDialog extends StatefulWidget {
  const _FormDialog({required this.title, this.intro, required this.fields, required this.submit, required this.danger, required this.onSubmit});

  final String title;
  final String? intro;
  final List<FieldSpec> fields;
  final String submit;
  final bool danger;
  final Future<void> Function(Map<String, Object?> values) onSubmit;

  @override
  State<_FormDialog> createState() => _FormDialogState();
}

class _FormDialogState extends State<_FormDialog> {
  final _form = GlobalKey<FormState>();
  final _text = <String, TextEditingController>{};
  final _values = <String, Object?>{};
  Map<String, String> _serverErrors = const {};
  String? _problem;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    for (final f in widget.fields) {
      switch (f) {
        case TextSpec(:final initial):
          _text[f.key] = TextEditingController(text: initial ?? '');
        case IntSpec(:final initial):
          _text[f.key] = TextEditingController(text: initial?.toString() ?? '');
        case ChoiceSpec(:final initial):
          _values[f.key] = initial;
        case SwitchSpec(:final initial):
          _values[f.key] = initial;
      }
    }
  }

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, Object?> _collect() {
    final out = <String, Object?>{};
    for (final f in widget.fields) {
      switch (f) {
        case TextSpec(:final nullIfEmpty):
          final v = _text[f.key]!.text.trim();
          if (v.isNotEmpty) {
            out[f.key] = v;
          } else if (nullIfEmpty) {
            out[f.key] = null;
          }
        case IntSpec():
          final v = int.tryParse(_text[f.key]!.text.trim());
          if (v != null) out[f.key] = v;
        case ChoiceSpec() || SwitchSpec():
          out[f.key] = _values[f.key];
      }
    }
    return out;
  }

  Future<void> _submit() async {
    setState(() {
      _serverErrors = const {};
      _problem = null;
    });
    if (!_form.currentState!.validate()) return;
    final values = _collect();
    setState(() => _busy = true);
    try {
      await widget.onSubmit(values);
      if (mounted) Navigator.pop(context, values);
    } on ApiException catch (e) {
      if (!mounted) return;
      final known = widget.fields.map((f) => f.key).toSet();
      final byField = {for (final x in e.fieldErrors.entries) if (known.contains(x.key)) x.key: x.value};
      setState(() {
        _busy = false;
        _serverErrors = byField;
        _problem = byField.length == e.fieldErrors.length && byField.isNotEmpty ? null : e.displayMessage;
      });
      _form.currentState!.validate();
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _problem = messageOf(e);
        });
      }
    }
  }

  Widget _field(FieldSpec f) {
    final serverError = _serverErrors[f.key];
    switch (f) {
      case TextSpec():
        return TextFormField(
          controller: _text[f.key],
          minLines: f.lines,
          maxLines: f.lines == 1 ? 1 : f.lines + 3,
          maxLength: f.maxLength,
          obscureText: f.obscure,
          decoration: InputDecoration(labelText: f.label, hintText: f.hint, helperText: f.help, helperMaxLines: 3),
          validator: (v) {
            if (serverError != null) return serverError;
            if (f.required && (v == null || v.trim().isEmpty)) return 'Required.';
            return null;
          },
        );
      case IntSpec():
        return TextFormField(
          controller: _text[f.key],
          keyboardType: TextInputType.numberWithOptions(signed: f.allowNegative),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(f.allowNegative ? r'^-?\d*' : r'^\d*'))],
          decoration: InputDecoration(labelText: f.label, helperText: f.help, helperMaxLines: 3),
          validator: (v) {
            if (serverError != null) return serverError;
            final text = (v ?? '').trim();
            if (text.isEmpty) return f.required ? 'Required.' : null;
            final n = int.tryParse(text);
            if (n == null) return 'Enter a whole number.';
            if (f.min != null && n < f.min!) return 'At least ${f.min}.';
            if (f.max != null && n > f.max!) return 'At most ${f.max}.';
            return null;
          },
        );
      case ChoiceSpec():
        return _choice(f, serverError);
      case SwitchSpec():
        return SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(f.label),
          subtitle: f.help == null ? null : Text(f.help!),
          value: _values[f.key] as bool,
          onChanged: _busy ? null : (v) => setState(() => _values[f.key] = v),
        );
    }
  }

  Widget _choice<T>(ChoiceSpec<T> f, String? serverError) => DropdownButtonFormField<T>(
    initialValue: _values[f.key] as T,
    decoration: InputDecoration(labelText: f.label, helperText: f.help, errorText: serverError),
    items: [for (final (v, l) in f.options) DropdownMenuItem(value: v, child: Text(l))],
    onChanged: _busy ? null : (v) => setState(() => _values[f.key] = v),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 480,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.intro != null) ...[Text(widget.intro!), const SizedBox(height: 16)],
                for (final f in widget.fields) ...[_field(f), const SizedBox(height: 14)],
                if (_problem != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(_problem!, style: TextStyle(color: scheme.error, fontWeight: FontWeight.w600)),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          style: widget.danger ? FilledButton.styleFrom(backgroundColor: HiveColors.ember, foregroundColor: HiveColors.white) : null,
          onPressed: _busy ? null : _submit,
          child: _busy ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(widget.submit),
        ),
      ],
    );
  }
}
