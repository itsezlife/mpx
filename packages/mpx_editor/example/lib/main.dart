import 'package:flutter/material.dart';
import 'package:mpx_editor/mpx_editor.dart';
import 'package:mpx_editor_example/crop_page.dart';
import 'package:mpx_editor_example/editor_page.dart';
import 'package:mpx_editor_example/entities_page.dart';
import 'package:mpx_editor_example/own_screen_page.dart';
import 'package:mpx_editor_example/paint_page.dart';

void main() => runApp(const EditorExample());

/// A list of pages, one per part of the package a host can take alone.
class EditorExample extends StatelessWidget {
  const EditorExample({super.key});

  static const Map<String, Widget> _pages = {
    'The whole editor': EditorPage(),
    'Own screen over the session': OwnScreenPage(),
    'Crop alone': CropPage(),
    'Paint alone': PaintPage(),
    'Texts and stickers': EntitiesPage(),
  };

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'mpx_editor',
    theme: ThemeData.dark(),
    // Handles follow the finger or the mouse of now.
    builder: (context, child) => EditInputClassScope(child: child!),
    home: Scaffold(
      appBar: AppBar(title: const Text('mpx_editor')),
      body: Builder(
        builder: (context) => ListView(
          children: [
            for (final MapEntry(key: name, value: page) in _pages.entries)
              ListTile(
                title: Text(name),
                onTap: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute<void>(builder: (_) => page)),
              ),
          ],
        ),
      ),
    ),
  );
}
