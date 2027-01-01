import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/services/providers.dart';
import '../../../core/utils/dates.dart';
import '../../../data/models/journal_record.dart';
import '../../../data/repositories/settings_repository.dart';
import '../../../shared/widgets/dialogs.dart';

/// Writes or edits the statement of one day. Unsaved text is kept as a draft,
/// so a phone call or a closed app does not lose it.
class EditorScreen extends ConsumerStatefulWidget {
  const EditorScreen({
    required this.date,
    this.transcript,
    this.replacing = false,
    super.key,
  });

  final String date;

  /// Text from voice input, to be checked before saving.
  final String? transcript;

  /// Starts empty although the day already has a statement.
  final bool replacing;

  @override
  ConsumerState<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends ConsumerState<EditorScreen>
    with WidgetsBindingObserver {
  final _text = TextEditingController();
  late final SettingsRepository _settings = ref.read(
    settingsRepositoryProvider,
  );
  Timer? _draftTimer;
  String _original = '';
  bool _loading = true;
  bool _saving = false;
  bool _closed = false;

  String get _draftKey => 'draft:${widget.date}';
  bool get _changed => _text.text.trim() != _original.trim();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  Future<void> _load() async {
    final transcript = widget.transcript;
    final existing = await ref.read(journalProvider).findByDate(widget.date);
    final draft = await _settings.read(_draftKey);
    if (!mounted) return;
    if (!widget.replacing && transcript == null) {
      _original = existing?.statement ?? '';
    }
    _text.text = transcript ?? draft ?? _original;
    _text.addListener(_onChanged);
    setState(() => _loading = false);
    if (transcript != null) _saveDraft();
  }

  void _onChanged() {
    setState(() {});
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 500), _saveDraft);
  }

  void _saveDraft() {
    _draftTimer?.cancel();
    if (_closed) return;
    final text = _text.text;
    unawaited(
      _settings.write(
        _draftKey,
        _changed && text.trim().isNotEmpty ? text : null,
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && !_loading) _saveDraft();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _draftTimer?.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<void> _close() async {
    _closed = true;
    _draftTimer?.cancel();
    await _settings.write(_draftKey, null);
    if (mounted) context.pop();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final saved = await guarded(context, () async {
      final journal = ref.read(journalProvider);
      final existing = await journal.findByDate(widget.date);
      final type = widget.transcript != null
          ? InputType.voice
          : widget.replacing || existing == null
          ? InputType.text
          : existing.inputType;
      return journal.saveForDate(widget.date, _text.text, type);
    });
    if (saved == null) {
      if (mounted) setState(() => _saving = false);
      return;
    }
    await _close();
  }

  Future<void> _cancel() async {
    if (_changed && _text.text.trim().isNotEmpty) {
      final discard = await confirm(
        context,
        title: 'Discard your changes?',
        message: 'What you wrote here has not been saved.',
        action: 'Discard',
        destructive: true,
      );
      if (!discard) return;
    }
    await _close();
  }

  @override
  Widget build(BuildContext context) {
    final date = tryParseDateKey(widget.date)!;
    final canSave = !_loading && !_saving && _text.text.trim().isNotEmpty;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: Text(DateFormat('EEEE, d MMMM').format(date)),
          actions: [
            TextButton(onPressed: _cancel, child: const Text('Cancel')),
            Padding(
              padding: const EdgeInsets.only(left: 4, right: 12),
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(64, 44)),
                onPressed: canSave ? _save : null,
                child: const Text('Save'),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: _loading
              ? const SizedBox.shrink()
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: TextField(
                      controller: _text,
                      autofocus: widget.transcript == null,
                      expands: true,
                      maxLines: null,
                      textAlignVertical: TextAlignVertical.top,
                      keyboardType: TextInputType.multiline,
                      textCapitalization: TextCapitalization.sentences,
                      // The words stay exactly as they are typed.
                      smartDashesType: SmartDashesType.disabled,
                      smartQuotesType: SmartQuotesType.disabled,
                      style: AppTheme.words(context),
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.fromLTRB(28, 20, 28, 28),
                        hintText: "What's the reason today?",
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
