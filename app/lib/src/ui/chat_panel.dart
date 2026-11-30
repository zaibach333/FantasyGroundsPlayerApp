import 'package:flutter/material.dart';

import '../connection.dart';
import '../format.dart';

/// The FGU chat log, plus a box to speak as the current character.
class ChatPanel extends StatefulWidget {
  const ChatPanel({super.key, required this.link, required this.actor});
  final TableLink link;
  final String actor;

  @override
  State<ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends State<ChatPanel> {
  final _text = TextEditingController();

  void _send() {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    widget.link.say(widget.actor, t);
    _text.clear();
  }

  @override
  Widget build(BuildContext context) {
    final msgs = widget.link.chat;
    return Column(children: [
      Expanded(
        child: msgs.isEmpty
            ? const Center(child: Text('No messages yet.'))
            : ListView.builder(
                reverse: true,
                padding: const EdgeInsets.all(8),
                itemCount: msgs.length,
                itemBuilder: (context, i) => _MessageTile(msg: msgs[msgs.length - 1 - i]),
              ),
      ),
      const Divider(height: 1),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _text,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Say something as ${widget.link.nameOf(widget.actor)}',
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            IconButton(onPressed: _send, icon: const Icon(Icons.send)),
          ]),
        ),
      ),
    ]);
  }
}

class _MessageTile extends StatelessWidget {
  const _MessageTile({required this.msg});
  final ChatMessage msg;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final emote = msg.mode == 'emote' || msg.font.contains('emote');
    final system = msg.sender.isEmpty;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: msg.dice.isNotEmpty ? scheme.surfaceContainerHighest : scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (!system) Text(msg.sender, style: const TextStyle(fontWeight: FontWeight.bold)),
              if (msg.text.isNotEmpty)
                Text(formattedToPlain(msg.text),
                    style: emote ? const TextStyle(fontStyle: FontStyle.italic) : null),
              if (msg.dice.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Wrap(spacing: 4, runSpacing: 4, children: [
                    for (final d in msg.dice)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          border: Border.all(color: scheme.outline),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text('${d.type.replaceFirst('-', '')} ${plain(d.result)}',
                            style: TextStyle(
                                fontSize: 12,
                                decoration: d.dropped ? TextDecoration.lineThrough : null)),
                      ),
                    if ((msg.mod ?? 0) != 0) Text(signed(msg.mod), style: const TextStyle(fontSize: 12)),
                  ]),
                ),
            ]),
          ),
          if (msg.total != null)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: CircleAvatar(
                radius: 22,
                backgroundColor: scheme.primary,
                child: Text(plain(msg.total),
                    style: TextStyle(color: scheme.onPrimary, fontWeight: FontWeight.bold, fontSize: 18)),
              ),
            ),
        ]),
      ),
    );
  }
}
