import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/storage/hive_storage.dart';

/// Shared multi-email chip input with persistent history and top-5 suggestions.
class MultiEmailChipInput extends StatefulWidget {
  final String label;
  final String? helperText;
  final List<String> emails;
  final bool isReadonly;
  final ValueChanged<String> onAdd;
  final ValueChanged<String> onRemove;
  final Widget? headerAction;
  final Iterable<String> extraSuggestions;
  final String hintText;
  final Color chipBackgroundColor;
  final Color chipBorderColor;
  final Color chipTextColor;

  const MultiEmailChipInput({
    super.key,
    required this.label,
    required this.emails,
    required this.isReadonly,
    required this.onAdd,
    required this.onRemove,
    this.helperText,
    this.headerAction,
    this.extraSuggestions = const [],
    this.hintText = 'Add Email...',
    this.chipBackgroundColor = const Color(0xFFF8FAFC),
    this.chipBorderColor = const Color(0xFFE2E8F0),
    this.chipTextColor = const Color(0xFF0F172A),
  });

  @override
  State<MultiEmailChipInput> createState() => _MultiEmailChipInputState();
}

class _MultiEmailChipInputState extends State<MultiEmailChipInput> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submitInput() async {
    final raw = _controller.text.trim();
    if (raw.isEmpty) return;

    final candidates = raw
        .split(RegExp(r'[,;\s]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    var addedAny = false;
    for (final candidate in candidates) {
      if (!candidate.contains('@') || !candidate.contains('.')) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Invalid email: $candidate'),
              backgroundColor: const Color(0xFFD97706),
              duration: const Duration(seconds: 2),
            ),
          );
        }
        continue;
      }
      await _addEmail(candidate);
      addedAny = true;
    }

    if (addedAny) {
      _controller.clear();
      if (mounted) setState(() {});
    }
  }

  Future<void> _addEmail(String email) async {
    final trimmed = email.trim();
    if (trimmed.isEmpty) return;
    await HiveStorage.saveRecipientEmail(trimmed);
    final alreadyExists = widget.emails.any(
      (e) => e.trim().toLowerCase() == trimmed.toLowerCase(),
    );
    if (!alreadyExists) {
      widget.onAdd(trimmed);
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final suggestions = widget.isReadonly
        ? const <String>[]
        : HiveStorage.topRecipientEmailSuggestions(
            query: _controller.text,
            exclude: widget.emails,
            extraPool: widget.extraSuggestions,
            limit: 5,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              widget.label,
              style: GoogleFonts.outfit(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF0F172A),
              ),
            ),
            if (widget.headerAction != null && !widget.isReadonly)
              widget.headerAction!,
          ],
        ),
        if (widget.helperText != null && widget.helperText!.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            widget.helperText!,
            style: GoogleFonts.outfit(
              fontSize: 11.5,
              color: const Color(0xFF64748B),
            ),
          ),
        ],
        if (widget.emails.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: widget.emails.map((email) {
              return Container(
                padding: EdgeInsets.only(
                  left: 10,
                  right: widget.isReadonly ? 10 : 6,
                  top: 5,
                  bottom: 5,
                ),
                decoration: BoxDecoration(
                  color: widget.chipBackgroundColor,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: widget.chipBorderColor),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        email,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.outfit(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: widget.chipTextColor,
                        ),
                      ),
                    ),
                    if (!widget.isReadonly) ...[
                      const SizedBox(width: 4),
                      InkWell(
                        onTap: () => widget.onRemove(email),
                        borderRadius: BorderRadius.circular(10),
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: Icon(
                            Icons.close_rounded,
                            size: 13,
                            color: widget.chipTextColor.withValues(alpha: 0.7),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            }).toList(),
          ),
        ],
        if (!widget.isReadonly) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _controller,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.done,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _submitInput(),
                  style: GoogleFonts.outfit(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF0F172A),
                  ),
                  decoration: InputDecoration(
                    hintText: widget.hintText,
                    hintStyle: GoogleFonts.outfit(
                      fontSize: 13,
                      color: const Color(0xFF64748B).withValues(alpha: 0.7),
                    ),
                    filled: true,
                    fillColor: Colors.white,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(
                        color: Color(0xFF1A73E8),
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: _submitInput,
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF1A73E8),
                  backgroundColor: Colors.white,
                  side: const BorderSide(color: Color(0xFFE2E8F0)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  minimumSize: const Size(0, 38),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: Text(
                  'Add',
                  style: GoogleFonts.outfit(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (suggestions.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Suggestions:',
                  style: GoogleFonts.outfit(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF64748B),
                  ),
                ),
                ...suggestions.map(
                  (suggestion) => InkWell(
                    onTap: () async {
                      _controller.clear();
                      await _addEmail(suggestion);
                    },
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFBFDBFE)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.add_rounded,
                            size: 13,
                            color: Color(0xFF1A73E8),
                          ),
                          const SizedBox(width: 3),
                          Text(
                            suggestion,
                            style: GoogleFonts.outfit(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF1A73E8),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ],
    );
  }
}
