import 'dart:ui' as ui show Image;

import 'package:flutter/widgets.dart';
import 'package:mpx_player/src/web/web_picture_js.dart';

/// The frames of the page's video element: Flutter has no textures there.
Widget $playerTexture(int textureId) => switch (WebPicture$JS.of(textureId)) {
  null => const SizedBox.shrink(),
  final picture => ValueListenableBuilder<ui.Image?>(
    valueListenable: picture,
    builder: (context, image, _) => RawImage(image: image, fit: BoxFit.fill),
  ),
};
