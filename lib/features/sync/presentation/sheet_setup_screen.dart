import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/errors/app_exception.dart';
import '../../google_sheets/services/sheets_api.dart';
import '../models/sync_models.dart';
import '../providers/sync_controller.dart';
import '../services/sync_service.dart';

/// Three steps: open the spreadsheet, pick the worksheet, choose how the first
/// sync should go.
class SheetSetupScreen extends ConsumerStatefulWidget {
  const SheetSetupScreen({super.key});

  @override
  ConsumerState<SheetSetupScreen> createState() => _SheetSetupScreenState();
}

class _SheetSetupScreenState extends ConsumerState<SheetSetupScreen> {
  late final _link = TextEditingController(
    text: ref.read(syncControllerProvider).valueOrNull?.target?.spreadsheetId,
  );
  bool _busy = false;
  String? _error;
  String? _id;
  SpreadsheetInfo? _info;
  String _worksheet = defaultWorksheet;
  SyncPreview? _preview;
  SyncMode _mode = SyncMode.both;

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function(SyncController sync) step) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await step(ref.read(syncControllerProvider.notifier));
    } catch (error) {
      _error = userMessage(error);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _open() => _run((sync) async {
    final (id, info) = await sync.findSpreadsheet(_link.text);
    _id = id;
    _info = info;
    _worksheet = defaultWorksheet;
  });

  Future<void> _prepare() => _run((sync) async {
    _preview = await sync.useWorksheet(_id!, _info!, _worksheet);
  });

  Future<void> _start() => _run((sync) async {
    await sync.start(_mode);
    if (mounted) context.pop();
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Spreadsheet')),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (_preview != null)
                ..._firstSync(_preview!)
              else if (_info != null)
                ..._worksheets(_info!)
              else
                ..._spreadsheet(),
              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );

  Widget _button(String label, VoidCallback action) => FilledButton(
    onPressed: _busy ? null : action,
    child: Text(_busy ? 'Please wait…' : label),
  );

  List<Widget> _spreadsheet() => [
    const Text(
      'Create a spreadsheet in Google Sheets, or open an existing one, and '
      'paste its link here. Keep it private.',
    ),
    const SizedBox(height: 16),
    TextField(
      controller: _link,
      autocorrect: false,
      keyboardType: TextInputType.url,
      decoration: const InputDecoration(
        labelText: 'Spreadsheet link or ID',
        border: OutlineInputBorder(),
      ),
      onSubmitted: (_) => _busy ? null : _open(),
    ),
    const SizedBox(height: 16),
    _button('Open spreadsheet', _open),
  ];

  List<Widget> _worksheets(SpreadsheetInfo info) {
    final isNew = !info.worksheets.contains(defaultWorksheet);
    return [
      Text(info.title, style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      const Text(
        'Choose the worksheet for your statements. A worksheet that holds '
        'anything else is refused and not changed.',
      ),
      const SizedBox(height: 8),
      RadioGroup<String>(
        groupValue: _worksheet,
        onChanged: (value) => setState(() => _worksheet = value!),
        child: Column(
          children: [
            for (final name in {defaultWorksheet, ...info.worksheets})
              RadioListTile<String>(
                contentPadding: EdgeInsets.zero,
                value: name,
                title: Text(name),
                subtitle: name == defaultWorksheet
                    ? Text(isNew ? 'Will be created' : 'Recommended')
                    : null,
              ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      _button('Use this worksheet', _prepare),
    ];
  }

  List<Widget> _firstSync(SyncPreview preview) => [
    Text('First sync', style: Theme.of(context).textTheme.titleLarge),
    const SizedBox(height: 12),
    Text('On this phone: ${preview.localCount} statements'),
    Text('In the spreadsheet: ${preview.remoteCount} statements'),
    if (preview.conflicts > 0)
      Text(
        'Different versions: ${preview.conflicts}. You decide on them next.',
      ),
    for (final row in preview.malformed.take(5))
      Text(
        '$row Skipped.',
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    if (preview.malformed.length > 5)
      Text('${preview.malformed.length - 5} more rows are not readable.'),
    const SizedBox(height: 12),
    RadioGroup<SyncMode>(
      groupValue: _mode,
      onChanged: (value) => setState(() => _mode = value!),
      child: const Column(
        children: [
          RadioListTile(
            contentPadding: EdgeInsets.zero,
            value: SyncMode.both,
            title: Text('Merge both'),
            subtitle: Text('Each side receives what it is missing.'),
          ),
          RadioListTile(
            contentPadding: EdgeInsets.zero,
            value: SyncMode.uploadOnly,
            title: Text('Back up this phone first'),
            subtitle: Text('Only send statements to the spreadsheet.'),
          ),
          RadioListTile(
            contentPadding: EdgeInsets.zero,
            value: SyncMode.downloadOnly,
            title: Text('Import from the spreadsheet first'),
            subtitle: Text('Only bring statements to this phone.'),
          ),
        ],
      ),
    ),
    const Text(
      'After this first step, changes are synced in both directions '
      'automatically.',
    ),
    const SizedBox(height: 16),
    _button('Start', _start),
  ];
}
