import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:mpx_core/mpx_core.dart';

/// OpenGL ES on the machine the tests run on, without a window: the compiler
/// and the arithmetic an Android program meets, for want of a phone.
///
/// Linux has the libraries in the system. A Mac has none, but whatever is built
/// on Chromium carries them (`libEGL.dylib`, `libGLESv2.dylib`): the directory
/// `MPX_GLES_DIR` names is tried, then the editor most Macs here have.
final class Gles {
  Gles._(this._egl, this._gl, this._display, this._surface, this._context);

  /// A context of OpenGL ES [version], current on this thread; null when this
  /// machine has no library for one.
  static Gles? open({required int version}) {
    final (egl, gl) = _libraries() ?? (null, null);
    if (egl == null || gl == null) return null;
    final display = egl
        .lookupFunction<_Handle Function(_Handle), _Handle Function(_Handle)>(
          'eglGetDisplay',
        )(nullptr);
    final started = egl
        .lookupFunction<
          Uint32 Function(_Handle, Pointer<Int32>, Pointer<Int32>),
          int Function(_Handle, Pointer<Int32>, Pointer<Int32>)
        >('eglInitialize')(display, nullptr, nullptr);
    if (started == 0) return null;
    return using((arena) {
      final config = arena<_Handle>();
      final count = arena<Int32>();
      // A buffer off screen, OpenGL ES 2 and up, eight bits a channel.
      egl.lookupFunction<
        Uint32 Function(
          _Handle,
          Pointer<Int32>,
          Pointer<_Handle>,
          Int32,
          Pointer<Int32>,
        ),
        int Function(
          _Handle,
          Pointer<Int32>,
          Pointer<_Handle>,
          int,
          Pointer<Int32>,
        )
      >('eglChooseConfig')(
        display,
        arena.ints([
          ...[0x3033, 1, 0x3040, 4, 0x3024, 8, 0x3023, 8, 0x3022, 8],
          _none,
        ]),
        config,
        1,
        count,
      );
      if (count.value == 0) return null;
      final surface = egl
          .lookupFunction<
            _Handle Function(_Handle, _Handle, Pointer<Int32>),
            _Handle Function(_Handle, _Handle, Pointer<Int32>)
          >(
            'eglCreatePbufferSurface',
          )(display, config.value, arena.ints([0x3057, 1, 0x3056, 1, _none]));
      final context =
          egl.lookupFunction<
            _Handle Function(_Handle, _Handle, _Handle, Pointer<Int32>),
            _Handle Function(_Handle, _Handle, _Handle, Pointer<Int32>)
          >('eglCreateContext')(
            display,
            config.value,
            nullptr,
            arena.ints([0x3098, version, _none]),
          );
      if (surface == nullptr || context == nullptr) return null;
      final gles = Gles._(egl, gl, display, surface, context);
      return gles._makeCurrent(surface, context) ? gles : null;
    });
  }

  static (DynamicLibrary, DynamicLibrary)? _libraries() {
    if (Platform.isLinux) {
      try {
        return (
          DynamicLibrary.open('libEGL.so.1'),
          DynamicLibrary.open('libGLESv2.so.2'),
        );
        // What a library that is not there throws.
        // ignore: avoid_catching_errors
      } on ArgumentError {
        return null;
      }
    }
    if (!Platform.isMacOS) return null;
    final directories = [
      ?Platform.environment['MPX_GLES_DIR'],
      '$_editor/Electron Framework.framework/Versions/A/Libraries',
    ];
    for (final directory in directories) {
      if (!File('$directory/libEGL.dylib').existsSync()) continue;
      try {
        return (
          DynamicLibrary.open('$directory/libEGL.dylib'),
          DynamicLibrary.open('$directory/libGLESv2.dylib'),
        );
        // What a library built for another processor throws.
        // ignore: avoid_catching_errors
      } on ArgumentError {
        continue;
      }
    }
    return null;
  }

  final DynamicLibrary _egl;
  final DynamicLibrary _gl;
  final _Handle _display;
  final _Handle _surface;
  final _Handle _context;

  /// [picture] drawn over the whole of a picture of the same size by the
  /// program of [vertex] and [fragment], with the attribute `aPlace`, the
  /// picture as `uPicture`, [table] as `uCurveTable`, and [uniforms].
  PixelImage draw({
    required String vertex,
    required String fragment,
    required PixelImage picture,
    required Map<String, List<double>> uniforms,
    PixelImage? table,
  }) => using((arena) {
    final MediaDimensions(:width, :height) = picture.size;
    final program = _program(vertex, fragment, arena);
    _call1('glUseProgram', program);
    final ids = arena<Uint32>(2);
    final textures = [
      _texture(picture, linear: false, arena),
      if (table != null) _texture(table, linear: true, arena),
    ];
    // A picture of its own to draw into, as the frames of a chain are.
    final target = _texture(
      PixelImage(size: picture.size, rgba: Uint8List(width * height * 4)),
      linear: false,
      arena,
    );
    _names('glGenFramebuffers', ids);
    _gl.lookupFunction<Void Function(Uint32, Uint32), void Function(int, int)>(
      'glBindFramebuffer',
    )(_framebuffer, ids.value);
    _gl.lookupFunction<
      Void Function(Uint32, Uint32, Uint32, Uint32, Int32),
      void Function(int, int, int, int, int)
    >('glFramebufferTexture2D')(_framebuffer, 0x8CE0, _texture2d, target, 0);
    final status = _gl
        .lookupFunction<Uint32 Function(Uint32), int Function(int)>(
          'glCheckFramebufferStatus',
        );
    if (status(_framebuffer) != 0x8CD5) throw StateError('no framebuffer');
    _gl.lookupFunction<
      Void Function(Int32, Int32, Int32, Int32),
      void Function(int, int, int, int)
    >('glViewport')(0, 0, width, height);

    final placeOf = _gl
        .lookupFunction<
          Int32 Function(Uint32, Pointer<Utf8>),
          int Function(int, Pointer<Utf8>)
        >('glGetUniformLocation');
    int uniform(String name) =>
        placeOf(program, name.toNativeUtf8(allocator: arena));
    final setSampler = _gl
        .lookupFunction<Void Function(Int32, Int32), void Function(int, int)>(
          'glUniform1i',
        );
    for (final (unit, texture) in textures.indexed) {
      _call1('glActiveTexture', 0x84C0 + unit);
      _gl.lookupFunction<
        Void Function(Uint32, Uint32),
        void Function(int, int)
      >('glBindTexture')(_texture2d, texture);
      setSampler(uniform(['uPicture', 'uCurveTable'][unit]), unit);
    }
    for (final MapEntry(key: name, :value) in uniforms.entries) {
      _gl.lookupFunction<
        Void Function(Int32, Int32, Pointer<Float>),
        void Function(int, int, Pointer<Float>)
      >('glUniform${value.length}fv')(uniform(name), 1, arena.floats(value));
    }

    final attributeOf = _gl
        .lookupFunction<
          Int32 Function(Uint32, Pointer<Utf8>),
          int Function(int, Pointer<Utf8>)
        >('glGetAttribLocation');
    final place = attributeOf(program, 'aPlace'.toNativeUtf8(allocator: arena));
    _gl.lookupFunction<
      Void Function(Uint32, Int32, Uint32, Uint8, Int32, Pointer<Float>),
      void Function(int, int, int, int, int, Pointer<Float>)
    >('glVertexAttribPointer')(
      place,
      2,
      0x1406,
      0,
      0,
      arena.floats(const [-1, -1, 1, -1, -1, 1, 1, 1]),
    );
    _call1('glEnableVertexAttribArray', place);
    _gl.lookupFunction<
      Void Function(Uint32, Int32, Int32),
      void Function(int, int, int)
    >('glDrawArrays')(5, 0, 4);

    final read = arena<Uint8>(width * height * 4);
    _gl.lookupFunction<
      Void Function(Int32, Int32, Int32, Int32, Uint32, Uint32, Pointer<Uint8>),
      void Function(int, int, int, int, int, int, Pointer<Uint8>)
    >('glReadPixels')(0, 0, width, height, _rgba, _bytes, read);
    final code = _gl.lookupFunction<Uint32 Function(), int Function()>(
      'glGetError',
    )();
    if (code != 0) throw StateError('OpenGL error 0x${code.toRadixString(16)}');
    return PixelImage(
      size: picture.size,
      rgba: Uint8List.fromList(read.asTypedList(width * height * 4)),
    );
  });

  /// [picture] with [layers] blended over it, the last in front, by the
  /// program of [vertex] and [fragment], as `LayerProgram` runs it on Android.
  PixelImage lay({
    required String vertex,
    required String fragment,
    required PixelImage picture,
    required List<GlesLayer> layers,
  }) => using((arena) {
    final MediaDimensions(:width, :height) = picture.size;
    final program = _program(vertex, fragment, arena);
    _call1('glUseProgram', program);
    // The rows of a frame in a chain go up.
    final frame = _texture(_flipped(picture), linear: true, arena);
    final target = _texture(
      PixelImage(size: picture.size, rgba: Uint8List(width * height * 4)),
      linear: false,
      arena,
    );
    final ids = arena<Uint32>();
    _names('glGenFramebuffers', ids);
    _call2('glBindFramebuffer', _framebuffer, ids.value);
    _gl.lookupFunction<
      Void Function(Uint32, Uint32, Uint32, Uint32, Int32),
      void Function(int, int, int, int, int)
    >('glFramebufferTexture2D')(_framebuffer, 0x8CE0, _texture2d, target, 0);
    _gl.lookupFunction<
      Void Function(Int32, Int32, Int32, Int32),
      void Function(int, int, int, int)
    >('glViewport')(0, 0, width, height);

    void draw(int texture, GlesLayer layer) {
      _call1('glActiveTexture', 0x84C0);
      _call2('glBindTexture', _texture2d, texture);
      for (final MapEntry(key: name, :value) in {
        'uSize': [layer.width, layer.height],
        'uStep': layer.step,
        'uTaps': [layer.taps],
      }.entries) {
        final place = _gl
            .lookupFunction<
              Int32 Function(Uint32, Pointer<Utf8>),
              int Function(int, Pointer<Utf8>)
            >('glGetUniformLocation');
        _gl.lookupFunction<
          Void Function(Int32, Int32, Pointer<Float>),
          void Function(int, int, Pointer<Float>)
        >('glUniform${value.length}fv')(
          place(program, name.toNativeUtf8(allocator: arena)),
          1,
          arena.floats(value),
        );
      }
      final corner = _gl
          .lookupFunction<
            Int32 Function(Uint32, Pointer<Utf8>),
            int Function(int, Pointer<Utf8>)
          >('glGetAttribLocation')(
        program,
        'aCorner'.toNativeUtf8(allocator: arena),
      );
      _gl.lookupFunction<
        Void Function(Uint32, Int32, Uint32, Uint8, Int32, Pointer<Float>),
        void Function(int, int, int, int, int, Pointer<Float>)
      >('glVertexAttribPointer')(
        corner,
        4,
        0x1406,
        0,
        0,
        arena.floats(layer.corners),
      );
      _call1('glEnableVertexAttribArray', corner);
      _gl.lookupFunction<
        Void Function(Uint32, Int32, Int32),
        void Function(int, int, int)
      >('glDrawArrays')(5, 0, 4);
    }

    draw(
      frame,
      GlesLayer(
        picture: picture,
        corners: const [-1, -1, 0, 0, 1, -1, 1, 0, -1, 1, 0, 1, 1, 1, 1, 1],
        width: width.toDouble(),
        height: height.toDouble(),
        step: const [0, 0, 0, 0],
        taps: 1,
      ),
    );
    _call1('glEnable', 0x0BE2);
    _call2('glBlendFunc', 1, 0x0303);
    for (final layer in layers) {
      draw(_texture(layer.picture, linear: true, arena), layer);
    }
    _call1('glDisable', 0x0BE2);

    final read = arena<Uint8>(width * height * 4);
    _gl.lookupFunction<
      Void Function(Int32, Int32, Int32, Int32, Uint32, Uint32, Pointer<Uint8>),
      void Function(int, int, int, int, int, int, Pointer<Uint8>)
    >('glReadPixels')(0, 0, width, height, _rgba, _bytes, read);
    final code = _gl.lookupFunction<Uint32 Function(), int Function()>(
      'glGetError',
    )();
    if (code != 0) throw StateError('OpenGL error 0x${code.toRadixString(16)}');
    return _flipped(
      PixelImage(
        size: picture.size,
        rgba: Uint8List.fromList(read.asTypedList(width * height * 4)),
      ),
    );
  });

  static PixelImage _flipped(PixelImage image) {
    final row = image.size.width * 4;
    final rgba = Uint8List(image.rgba.length);
    for (var y = 0; y < image.size.height; y++) {
      final from = (image.size.height - 1 - y) * row;
      rgba.setRange(y * row, (y + 1) * row, image.rgba, from);
    }
    return PixelImage(size: image.size, rgba: rgba);
  }

  /// Lets the context go.
  void close() {
    _makeCurrent(nullptr, nullptr);
    for (final (name, handle) in [
      ('eglDestroyContext', _context),
      ('eglDestroySurface', _surface),
    ]) {
      _egl.lookupFunction<
        Uint32 Function(_Handle, _Handle),
        int Function(_Handle, _Handle)
      >(name)(_display, handle);
    }
  }

  bool _makeCurrent(_Handle surface, _Handle context) =>
      _egl.lookupFunction<
        Uint32 Function(_Handle, _Handle, _Handle, _Handle),
        int Function(_Handle, _Handle, _Handle, _Handle)
      >('eglMakeCurrent')(_display, surface, surface, context) !=
      0;

  int _program(String vertex, String fragment, Arena arena) {
    final program = _gl.lookupFunction<Uint32 Function(), int Function()>(
      'glCreateProgram',
    )();
    for (final (kind, text) in [(0x8B31, vertex), (0x8B30, fragment)]) {
      final shader = _gl
          .lookupFunction<Uint32 Function(Uint32), int Function(int)>(
            'glCreateShader',
          )(kind);
      final source = arena<Pointer<Utf8>>()
        ..value = text.toNativeUtf8(allocator: arena);
      _gl.lookupFunction<
        Void Function(Uint32, Int32, Pointer<Pointer<Utf8>>, Pointer<Int32>),
        void Function(int, int, Pointer<Pointer<Utf8>>, Pointer<Int32>)
      >('glShaderSource')(shader, 1, source, nullptr);
      _call1('glCompileShader', shader);
      _check('Shader', shader, 0x8B81, arena);
      _gl.lookupFunction<
        Void Function(Uint32, Uint32),
        void Function(int, int)
      >('glAttachShader')(program, shader);
    }
    _call1('glLinkProgram', program);
    _check('Program', program, 0x8B82, arena);
    return program;
  }

  void _check(String kind, int id, int what, Arena arena) {
    final done = arena<Int32>();
    _gl.lookupFunction<
      Void Function(Uint32, Uint32, Pointer<Int32>),
      void Function(int, int, Pointer<Int32>)
    >('glGet${kind}iv')(id, what, done);
    if (done.value != 0) return;
    const room = 4096;
    final log = arena<Uint8>(room);
    _gl.lookupFunction<
      Void Function(Uint32, Int32, Pointer<Int32>, Pointer<Uint8>),
      void Function(int, int, Pointer<Int32>, Pointer<Uint8>)
    >('glGet${kind}InfoLog')(id, room, nullptr, log);
    throw StateError('$kind refused: ${log.cast<Utf8>().toDartString()}');
  }

  int _texture(PixelImage image, Arena arena, {required bool linear}) {
    final id = arena<Uint32>();
    _names('glGenTextures', id);
    _gl.lookupFunction<Void Function(Uint32, Uint32), void Function(int, int)>(
      'glBindTexture',
    )(_texture2d, id.value);
    final set = _gl
        .lookupFunction<
          Void Function(Uint32, Uint32, Int32),
          void Function(int, int, int)
        >('glTexParameteri');
    final filter = linear ? 0x2601 : 0x2600;
    set(_texture2d, 0x2801, filter);
    set(_texture2d, 0x2800, filter);
    set(_texture2d, 0x2802, 0x812F);
    set(_texture2d, 0x2803, 0x812F);
    final bytes = arena<Uint8>(image.rgba.length);
    bytes.asTypedList(image.rgba.length).setAll(0, image.rgba);
    _gl.lookupFunction<
      Void Function(
        Uint32,
        Int32,
        Int32,
        Int32,
        Int32,
        Int32,
        Uint32,
        Uint32,
        Pointer<Uint8>,
      ),
      void Function(int, int, int, int, int, int, int, int, Pointer<Uint8>)
    >('glTexImage2D')(
      _texture2d,
      0,
      _rgba,
      image.size.width,
      image.size.height,
      0,
      _rgba,
      _bytes,
      bytes,
    );
    return id.value;
  }

  void _names(String function, Pointer<Uint32> ids) =>
      _gl.lookupFunction<
        Void Function(Int32, Pointer<Uint32>),
        void Function(int, Pointer<Uint32>)
      >(function)(1, ids);

  void _call1(String function, int argument) =>
      _gl.lookupFunction<Void Function(Uint32), void Function(int)>(function)(
        argument,
      );

  void _call2(String function, int first, int second) =>
      _gl.lookupFunction<
        Void Function(Uint32, Uint32),
        void Function(int, int)
      >(function)(first, second);

  static const String _editor =
      '/Applications/Visual Studio Code.app/Contents/Frameworks';
  static const int _none = 0x3038;
  static const int _texture2d = 0x0DE1;
  static const int _framebuffer = 0x8D40;
  static const int _rgba = 0x1908;
  static const int _bytes = 0x1401;
}

/// A picture for [Gles.lay] and the numbers of its place, as `LayerProgram`
/// takes them.
final class GlesLayer {
  /// Creates the layer.
  const GlesLayer({
    required this.picture,
    required this.corners,
    required this.width,
    required this.height,
    required this.step,
    required this.taps,
  });

  /// Premultiplied, its first row on top.
  final PixelImage picture;

  /// Of a triangle strip: the place from -1 to 1, y up, then the one in the
  /// picture.
  final List<double> corners;

  /// The picture as drawn, in output pixels.
  final double width;

  /// See [width].
  final double height;

  /// The place in the picture over an output pixel, right then down.
  final List<double> step;

  /// Samples across an output pixel.
  final double taps;
}

typedef _Handle = Pointer<Void>;

extension on Arena {
  Pointer<Int32> ints(List<int> values) {
    final result = this<Int32>(values.length);
    result.asTypedList(values.length).setAll(0, values);
    return result;
  }

  Pointer<Float> floats(List<double> values) {
    final result = this<Float>(values.length);
    result.asTypedList(values.length).setAll(0, values);
    return result;
  }
}
