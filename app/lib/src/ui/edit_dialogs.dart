import 'package:flutter/material.dart';

import '../format.dart';

Future<num?> editNumber(BuildContext context, String title, num? current, {String? help}) async {
  final c = TextEditingController(text: current == null ? '' : plain(current));
  final result = await showDialog<num>(
    context: context,
    builder: (context) {
      void done() => Navigator.pop(context, num.tryParse(c.text.trim()));
      return AlertDialog(
        title: Text(title),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (help != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(help)),
          TextField(
            controller: c,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(signed: true, decimal: true),
            onSubmitted: (_) => done(),
            decoration: const InputDecoration(border: OutlineInputBorder()),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: done, child: const Text('OK')),
        ],
      );
    },
  );
  return result;
}

Future<String?> editText(BuildContext context, String title, String current, {bool multiline = false}) {
  final c = TextEditingController(text: current);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 480,
        child: TextField(
          controller: c,
          autofocus: true,
          minLines: multiline ? 6 : 1,
          maxLines: multiline ? 16 : 1,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, c.text), child: const Text('Save')),
      ],
    ),
  );
}

/// Plain text back to FGU formattedtext paragraphs.
String plainToFormatted(String s) {
  String esc(String x) => x.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
  return s.split(RegExp(r'\n')).map((line) => '<p>${esc(line)}</p>').join();
}
