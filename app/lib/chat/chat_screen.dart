import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../agent/agent_loop.dart';
import 'agent_bloc.dart';
import 'tool_labels.dart';

/// Spec §11, screen 2: messages, a chip per tool call, and a confirm card
/// for every device-changing tool.
class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, this.micButton});

  /// Voice input (B12); omitted in tests.
  final Widget Function(void Function(String) onFinal, void Function(String) onPartial)? micButton;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send(String text) {
    if (text.trim().isEmpty) return;
    context.read<AgentBloc>().add(MessageSent(text));
    _input.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Chat')),
      body: BlocConsumer<AgentBloc, ChatState>(
        listenWhen: (a, b) => a.items.length != b.items.length,
        listener: (context, _) => WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }),
        builder: (context, s) {
          final confirm = s.pendingConfirm;
          return Column(
            children: [
              Expanded(
                child: s.items.isEmpty
                    ? const Center(child: Text('Ask about the device, e.g. "what\'s the temperature?"'))
                    : ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.all(12),
                        itemCount: s.items.length,
                        itemBuilder: (_, i) => _Bubble(s.items[i]),
                      ),
              ),
              if (confirm != null) _ConfirmCard(confirm),
              if (s.busy && confirm == null) const LinearProgressIndicator(minHeight: 2),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 4, 8),
                  child: Row(children: [
                    Expanded(
                      child: TextField(
                        controller: _input,
                        enabled: !s.busy,
                        textInputAction: TextInputAction.send,
                        onSubmitted: _send,
                        decoration: const InputDecoration(hintText: 'Message DeviceMate', border: OutlineInputBorder()),
                      ),
                    ),
                    if (widget.micButton != null && !s.busy)
                      widget.micButton!(_send, (partial) => _input.text = partial),
                    IconButton(
                      onPressed: s.busy ? null : () => _send(_input.text),
                      icon: const Icon(Icons.send),
                      tooltip: 'Send',
                    ),
                  ]),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.item);
  final ChatItem item;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (item.kind == ChatKind.tool) {
      final name = toolNameOf(item.text);
      return Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Chip(
            visualDensity: VisualDensity.compact,
            label: Text.rich(TextSpan(children: [
              TextSpan(text: toolLabel(name)),
              TextSpan(
                text: ' · $name',
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ])),
          ),
        ),
      );
    }
    final mine = item.kind == ChatKind.user;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: const BoxConstraints(maxWidth: 320),
        decoration: BoxDecoration(
          color: mine ? scheme.primaryContainer : scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(item.text),
      ),
    );
  }
}

class _ConfirmCard extends StatelessWidget {
  const _ConfirmCard(this.request);
  final ConfirmRequest request;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<AgentBloc>();
    return Card(
      margin: const EdgeInsets.all(12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(request.text, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              OutlinedButton(onPressed: () => bloc.add(const ConfirmAnswered(false)), child: const Text('Cancel')),
              const SizedBox(width: 12),
              FilledButton(onPressed: () => bloc.add(const ConfirmAnswered(true)), child: const Text('Confirm')),
            ]),
          ],
        ),
      ),
    );
  }
}
