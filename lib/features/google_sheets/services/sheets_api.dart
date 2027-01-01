import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../../core/errors/app_exception.dart';

enum SheetsErrorKind { network, auth, forbidden, notFound, busy, rejected }

class SheetsException extends AppException {
  const SheetsException(this.kind, super.message);

  final SheetsErrorKind kind;

  /// Whether waiting and trying again can help.
  bool get isTemporary =>
      kind == SheetsErrorKind.network || kind == SheetsErrorKind.busy;
}

class SpreadsheetInfo {
  const SpreadsheetInfo({required this.title, required this.worksheets});

  final String title;
  final List<String> worksheets;
}

/// Accepts a spreadsheet link or a bare ID. Returns null if it is neither.
String? parseSpreadsheetId(String input) {
  final text = input.trim();
  final fromUrl = RegExp(
    r'/spreadsheets/d/([A-Za-z0-9_-]{20,})',
  ).firstMatch(text);
  if (fromUrl != null) return fromUrl[1];
  return RegExp(r'^[A-Za-z0-9_-]{20,}$').hasMatch(text) ? text : null;
}

/// The few Google Sheets v4 calls the journal needs.
class SheetsApi {
  SheetsApi(this._client, {this.timeout = const Duration(seconds: 30)});

  final http.Client _client;
  final Duration timeout;

  static const _host = 'sheets.googleapis.com';

  Future<SpreadsheetInfo> getSpreadsheet(String token, String id) async {
    final json = await _send(token, 'GET', id, '', {
      'fields': 'properties.title,sheets.properties.title',
    });
    return SpreadsheetInfo(
      title: (json['properties'] as Map?)?['title'] as String? ?? 'Spreadsheet',
      worksheets: [
        for (final sheet in json['sheets'] as List? ?? const [])
          ((sheet as Map)['properties'] as Map)['title'] as String,
      ],
    );
  }

  Future<List<List<Object?>>> readRows(
    String token,
    String id,
    String worksheet,
  ) async {
    final range = Uri.encodeComponent('${_quote(worksheet)}!A:G');
    final json = await _send(token, 'GET', id, '/values/$range', {
      'valueRenderOption': 'UNFORMATTED_VALUE',
      'dateTimeRenderOption': 'SERIAL_NUMBER',
    });
    return [
      for (final row in json['values'] as List? ?? const [])
        List<Object?>.from(row as List),
    ];
  }

  Future<void> addWorksheet(String token, String id, String title) =>
      _send(token, 'POST', id, ':batchUpdate', const {}, {
        'requests': [
          {
            'addSheet': {
              'properties': {
                'title': title,
                'gridProperties': {'frozenRowCount': 1},
              },
            },
          },
        ],
      });

  /// Overwrites columns A to G of the given rows. `RAW` keeps text such as
  /// `=1+1` or `1/2` exactly as it was written.
  Future<void> updateRows(
    String token,
    String id,
    String worksheet,
    Map<int, List<Object>> rows,
  ) => _send(token, 'POST', id, '/values:batchUpdate', const {}, {
    'valueInputOption': 'RAW',
    'data': [
      for (final entry in rows.entries)
        {
          'range': '${_quote(worksheet)}!A${entry.key}:G${entry.key}',
          'values': [entry.value],
        },
    ],
  });

  Future<void> appendRows(
    String token,
    String id,
    String worksheet,
    List<List<Object>> rows,
  ) {
    final range = Uri.encodeComponent('${_quote(worksheet)}!A:G');
    return _send(
      token,
      'POST',
      id,
      '/values/$range:append',
      {'valueInputOption': 'RAW', 'insertDataOption': 'INSERT_ROWS'},
      {'values': rows},
    );
  }

  static String _quote(String title) => "'${title.replaceAll("'", "''")}'";

  Future<Map<String, Object?>> _send(
    String token,
    String method,
    String id,
    String path,
    Map<String, String> query, [
    Object? body,
  ]) async {
    final uri = Uri.parse(
      'https://$_host/v4/spreadsheets/$id$path',
    ).replace(queryParameters: query.isEmpty ? null : query);
    final request = http.Request(method, uri)
      ..headers['authorization'] = 'Bearer $token';
    if (body != null) {
      request.headers['content-type'] = 'application/json; charset=utf-8';
      request.body = jsonEncode(body);
    }
    final http.Response response;
    try {
      response = await http.Response.fromStream(
        await _client.send(request).timeout(timeout),
      ).timeout(timeout);
    } on TimeoutException {
      throw const SheetsException(
        SheetsErrorKind.network,
        'Google did not answer in time.',
      );
    } on SocketException {
      throw _offline;
    } on http.ClientException {
      throw _offline;
    } on HandshakeException {
      throw _offline;
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return jsonDecode(utf8.decode(response.bodyBytes))
          as Map<String, Object?>;
    }
    throw _error(response.statusCode);
  }

  static const _offline = SheetsException(
    SheetsErrorKind.network,
    'No internet connection. Your changes are saved and will sync later.',
  );

  static SheetsException _error(int status) => switch (status) {
    401 => const SheetsException(
      SheetsErrorKind.auth,
      'Google access has expired. Connect your account again.',
    ),
    403 => const SheetsException(
      SheetsErrorKind.forbidden,
      'This Google account cannot edit the spreadsheet, or the Google Sheets '
      'API is not enabled in your Google Cloud project.',
    ),
    404 => const SheetsException(
      SheetsErrorKind.notFound,
      'Spreadsheet not found. Check the link and the connected account.',
    ),
    429 || >= 500 => const SheetsException(
      SheetsErrorKind.busy,
      'Google Sheets is busy. The app will try again shortly.',
    ),
    _ => SheetsException(
      SheetsErrorKind.rejected,
      'Google Sheets refused the request (error $status).',
    ),
  };
}
