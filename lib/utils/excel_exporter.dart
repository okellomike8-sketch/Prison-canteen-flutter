import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

class ExcelExporter {
  static final DateFormat _dateFmt = DateFormat('yyyy-MM-dd HH:mm');

  static String _escapeCsv(dynamic value) {
    final raw = (value ?? '').toString();
    final escaped = raw.replaceAll('"', '""');
    return '"$escaped"';
  }

  static String _formatTs(dynamic ts) {
    if (ts is Timestamp) return _dateFmt.format(ts.toDate());
    if (ts is DateTime) return _dateFmt.format(ts);
    return '';
  }

  static Future<void> exportTransactionsCsv({
    required List<Map<String, dynamic>> rows,
    String fileName = 'inmate_transactions.csv',
  }) async {
    final buffer = StringBuffer();
    buffer.writeln(
      [
        'Date / Time',
        'Inmate ID',
        'Transaction Type',
        'Amount (UGX)',
        'Reference / Notes',
      ].map(_escapeCsv).join(','),
    );

    for (final row in rows) {
      final amt =
          ((row['amount'] as num?)?.toDouble() ?? 0.0).toStringAsFixed(0);
      buffer.writeln(
        [
          _escapeCsv(_formatTs(row['timestamp'])),
          _escapeCsv(row['inmateId']),
          _escapeCsv(row['transactionType']),
          _escapeCsv(amt),
          _escapeCsv(row['reference']),
        ].join(','),
      );
    }

    final bytes =
        Uint8List.fromList(utf8.encode('\uFEFF${buffer.toString()}'));
    final file = XFile.fromData(
      bytes,
      mimeType: 'text/csv',
      name: fileName,
    );
    await SharePlus.instance.share(
      ShareParams(
        files: [file],
        subject: 'Transactions Export',
        text: 'Exported transactions spreadsheet ($fileName).',
      ),
    );
  }

  static Future<void> exportStatementCsv({
    required String title,
    required List<Map<String, dynamic>> rows,
    String fileName = 'financial_statement.csv',
  }) async {
    final buffer = StringBuffer();
    buffer.writeln(_escapeCsv(title));
    buffer.writeln(
      [
        'Date / Time',
        'Inmate ID',
        'Type',
        'Deposit (UGX)',
        'Withdrawal / Charge (UGX)',
        'Running Balance (UGX)',
        'Reference',
      ].map(_escapeCsv).join(','),
    );

    double runningBalance = 0.0;
    double totalDeposits = 0.0;
    double totalOutflows = 0.0;

    for (final row in rows) {
      final amt = ((row['amount'] as num?)?.toDouble() ?? 0.0);
      final type = (row['transactionType'] ?? '').toString();
      final isDeposit = type.contains('Deposit');
      if (isDeposit) {
        totalDeposits += amt;
        runningBalance += amt;
      } else {
        totalOutflows += amt;
        runningBalance -= amt;
      }

      buffer.writeln(
        [
          _escapeCsv(_formatTs(row['timestamp'])),
          _escapeCsv(row['inmateId']),
          _escapeCsv(type),
          _escapeCsv(isDeposit ? amt.toStringAsFixed(0) : '0'),
          _escapeCsv(!isDeposit ? amt.toStringAsFixed(0) : '0'),
          _escapeCsv(runningBalance.toStringAsFixed(0)),
          _escapeCsv(row['reference']),
        ].join(','),
      );
    }

    buffer.writeln();
    buffer.writeln(
      '${_escapeCsv('Total Deposits')},${_escapeCsv(totalDeposits.toStringAsFixed(0))}',
    );
    buffer.writeln(
      '${_escapeCsv('Total Withdrawals & Charges')},${_escapeCsv(totalOutflows.toStringAsFixed(0))}',
    );
    buffer.writeln(
      '${_escapeCsv('Net Balance')},${_escapeCsv(runningBalance.toStringAsFixed(0))}',
    );

    final bytes =
        Uint8List.fromList(utf8.encode('\uFEFF${buffer.toString()}'));
    final file = XFile.fromData(
      bytes,
      mimeType: 'text/csv',
      name: fileName,
    );
    await SharePlus.instance.share(
      ShareParams(
        files: [file],
        subject: 'Financial Statement Export',
        text: '$title ($fileName)',
      ),
    );
  }
}
