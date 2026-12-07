import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

class AiChatMessage {
  const AiChatMessage({required this.isUser, required this.text});

  final bool isUser;
  final String text;
}

/// Bottom sheet for conversational AI plan edits.
class AiEditChatSheet extends StatefulWidget {
  const AiEditChatSheet({
    super.key,
    required this.onSubmit,
    this.initialMessages = const [],
  });

  final Future<String> Function(String prompt) onSubmit;
  final List<AiChatMessage> initialMessages;

  @override
  State<AiEditChatSheet> createState() => _AiEditChatSheetState();
}

class _AiEditChatSheetState extends State<AiEditChatSheet> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  late final List<AiChatMessage> _messages;
  bool _loading = false;
  String? _error;

  static const _suggestions = [
    'Add one more bedroom',
    'Add a balcony',
    'Enable Vastu layout',
    'Make it 2 floors',
    'Add car parking',
    'Add a pooja room',
  ];

  @override
  void initState() {
    super.initState();
    _messages = List<AiChatMessage>.from(widget.initialMessages);
    if (_messages.isEmpty) {
      _messages.add(
        const AiChatMessage(
          isUser: false,
          text:
              'Tell me how to change this plan - e.g. "add a bedroom", "make kitchen east", or "2 floors with parking".',
        ),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _send([String? preset]) async {
    final prompt = (preset ?? _controller.text).trim();
    if (prompt.isEmpty || _loading) return;

    setState(() {
      _loading = true;
      _error = null;
      _messages.add(AiChatMessage(isUser: true, text: prompt));
      _controller.clear();
    });
    _scrollToEnd();

    try {
      final reply = await widget.onSubmit(prompt);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _messages.add(AiChatMessage(isUser: false, text: reply));
      });
      _scrollToEnd();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString().replaceFirst('Exception: ', '');
        _messages.add(
          AiChatMessage(
            isUser: false,
            text: 'Could not apply that edit. ${_error ?? ''}',
          ),
        );
      });
      _scrollToEnd();
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent + 80,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final sheetHeight = MediaQuery.sizeOf(context).height * 0.72;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SizedBox(
        height: sheetHeight,
        child: Material(
          color: isDark ? const Color(0xFF121A24) : const Color(0xFFF8F4EC),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: isDark ? Colors.white24 : Colors.black26,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 8, 8),
                child: Row(
                  children: [
                    Icon(
                      Icons.auto_awesome_rounded,
                      color: isDark ? kRoyalGold : const Color(0xFF8A6A1F),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'AI Edit Chat',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: isDark ? kTitleDark : kTitleLight,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 40,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: _suggestions.length,
                  separatorBuilder: (_, index) => const SizedBox(width: 8),
                  itemBuilder: (context, index) {
                    final tip = _suggestions[index];
                    return ActionChip(
                      label: Text(tip),
                      onPressed: _loading ? null : () => _send(tip),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  itemCount: _messages.length + (_loading ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (_loading && index == _messages.length) {
                      return const Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: _TypingBubble(),
                        ),
                      );
                    }
                    final msg = _messages[index];
                    return _ChatBubble(message: msg, isDark: isDark);
                  },
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Colors.red.shade400,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          enabled: !_loading,
                          minLines: 1,
                          maxLines: 4,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _send(),
                          decoration: InputDecoration(
                            hintText: 'Describe the change...',
                            filled: true,
                            fillColor: isDark
                                ? const Color(0xFF1A2430)
                                : Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide: BorderSide(
                                color: isDark
                                    ? kCardBorderDark
                                    : const Color(0xFFD7C4A0),
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide: BorderSide(
                                color: isDark
                                    ? kCardBorderDark
                                    : const Color(0xFFD7C4A0),
                              ),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: _loading ? null : () => _send(),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFE2C170),
                          foregroundColor: const Color(0xFF141007),
                          padding: const EdgeInsets.all(14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: const Icon(Icons.send_rounded),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChatBubble extends StatelessWidget {
  const _ChatBubble({required this.message, required this.isDark});

  final AiChatMessage message;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final align = message.isUser ? Alignment.centerRight : Alignment.centerLeft;
    final bg = message.isUser
        ? (isDark ? const Color(0xFF2A3B52) : const Color(0xFF22344A))
        : (isDark ? const Color(0xFF1A2430) : Colors.white);
    final fg = message.isUser
        ? const Color(0xFFF7EFD8)
        : (isDark ? kTitleDark : kTitleLight);

    return Align(
      alignment: align,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 5),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(message.isUser ? 16 : 4),
            bottomRight: Radius.circular(message.isUser ? 4 : 16),
          ),
          border: message.isUser
              ? null
              : Border.all(
                  color: isDark ? kCardBorderDark : const Color(0xFFD7C4A0),
                ),
        ),
        child: Text(
          message.text,
          style: TextStyle(
            color: fg,
            fontSize: 14,
            height: 1.35,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _TypingBubble extends StatelessWidget {
  const _TypingBubble();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF1A2430)
            : Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: const SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
    );
  }
}
