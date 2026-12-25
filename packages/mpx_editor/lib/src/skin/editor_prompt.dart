import 'package:flutter/material.dart';
import 'package:mpx_editor/src/skin/editor_button.dart';
import 'package:mpx_editor/src/skin/editor_look.dart';

/// A question over the whole surface, on a barrier of its own. A tap beside
/// it, the system's back and the button that stays all answer no.
///
/// Show it with `EditPopups.show`, or for changes that would be dropped with
/// `EditPopups.askDiscard`.
class EditorPrompt extends StatelessWidget {
  /// Asks.
  const EditorPrompt({
    required this.look,
    required this.title,
    required this.text,
    required this.proceed,
    required this.onAnswer,
    super.key,
  });

  /// The look; its Cancel is the button that stays.
  final EditorLook look;

  /// What it is about.
  final String title;

  /// The question.
  final String text;

  /// The button that goes on.
  final String proceed;

  /// Gets the answer.
  final void Function({required bool proceeds}) onAnswer;

  @override
  Widget build(BuildContext context) {
    final EditorLook(:tokens, :labels) = look;
    final style = DefaultTextStyle.of(
      context,
    ).style.copyWith(color: tokens.foreground);
    void stay() => onAnswer(proceeds: false);
    return Stack(
      fit: StackFit.expand,
      children: [
        ModalBarrier(color: const Color(0x99000000), onDismiss: stay),
        SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Semantics(
                  scopesRoute: true,
                  namesRoute: true,
                  explicitChildNodes: true,
                  label: title,
                  child: Material(
                    color: tokens.prompt,
                    borderRadius: BorderRadius.circular(12),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                          child: Text(
                            title,
                            style: style.copyWith(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                          child: Text(text, style: style),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            EditorButton(
                              label: labels.cancel,
                              tokens: tokens,
                              onPressed: stay,
                            ),
                            EditorButton(
                              label: proceed,
                              tokens: tokens,
                              isAccented: true,
                              onPressed: () => onAnswer(proceeds: true),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
