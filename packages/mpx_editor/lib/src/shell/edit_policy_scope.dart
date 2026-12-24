import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mpx_editor/src/policy/edit_environment.dart';
import 'package:mpx_editor/src/shell/edit_input_class_scope.dart';
import 'package:mpx_editor/src/shell/edit_policy.dart';

/// Changes the policy of every editor below: [policy] is given the preset of
/// the live environment and returns the policy to use.
///
/// `(preset) => preset.copyWith(...)` changes a field and keeps the
/// platform's other values, a browser's live ones included.
///
/// ```dart
/// EditPolicyScope(
///   policy: (preset) => preset.copyWith(turnedOff: {EditTool.stickers}),
///   child: app,
/// )
/// ```
class EditPolicyScope extends InheritedWidget {
  /// Applies [policy] to the preset for the editors in [child].
  const EditPolicyScope({
    required this.policy,
    required super.child,
    super.key,
  });

  /// The policy to use, given the preset.
  final EditPolicy Function(EditPolicy preset) policy;

  /// The policy an editor at [context] uses: the live preset, changed by the
  /// closest scope and then by the editor's own [policy].
  ///
  /// [context] rebuilds when the window crosses a width class, the input
  /// class changes, or the theme or the scope does.
  static EditPolicy resolve(
    BuildContext context, {
    EditPolicy Function(EditPolicy preset)? policy,
    bool web = kIsWeb,
  }) {
    final preset = EditPolicy.forEnvironment(environmentOf(context, web: web));
    final scoped =
        context.dependOnInheritedWidgetOfExactType<EditPolicyScope>()?.policy(
          preset,
        ) ??
        preset;
    return policy?.call(scoped) ?? scoped;
  }

  /// The live environment at [context]: the theme's platform (or a browser),
  /// the window's width and the closest [EditInputClassScope]'s class. For an
  /// engine used without the full editor.
  static EditEnvironment environmentOf(
    BuildContext context, {
    bool web = kIsWeb,
  }) {
    final platform = Theme.of(context).platform;
    return EditEnvironment(
      platform: EditPlatform.from(platform, web: web),
      width: EditWidthClass.fromWidth(MediaQuery.widthOf(context)),
      input: EditInputClassScope.of(context),
    );
  }

  @override
  bool updateShouldNotify(EditPolicyScope oldWidget) =>
      policy != oldWidget.policy;
}
