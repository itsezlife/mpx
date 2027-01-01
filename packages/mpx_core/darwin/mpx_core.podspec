Pod::Spec.new do |s|
  s.name             = 'mpx_core'
  s.version          = '0.0.1'
  s.summary          = 'Native side of mpx_core: the frame texture host, the video compositor and the hand on the app\'s sound.'
  s.description      = 'The iOS and macOS frame texture host of mpx_core: a FlutterTexture per texture over a ring of IOSurface-backed CVPixelBuffers, with the C lock and post entry points render workers call through FFI; and the compositor mpx_capture and mpx_player draw the frames of a video with; and the side of the sound arbiter that owns the audio session; and the languages of the keyboards.'
  s.homepage         = 'https://github.com/itsezlife/mpx'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'mpx' => 'noreply@example.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.public_header_files = 'Classes/MpxCorePlugin.h'
  s.ios.dependency 'Flutter'
  s.osx.dependency 'FlutterMacOS'
  # iOS 15 and macOS 12 are the set's floor (spec, minimum versions).
  s.ios.deployment_target = '15.0'
  s.osx.deployment_target = '12.0'
  s.frameworks = 'AVFoundation', 'CoreVideo', 'ImageIO', 'Metal', 'VideoToolbox'
  s.ios.frameworks = 'CoreMotion', 'UIKit'
  s.osx.frameworks = 'AppKit', 'Carbon'
  # The languages of the keyboards are an API Apple wants a reason for.
  s.resource_bundles = { 'mpx_core_privacy' => ['Resources/PrivacyInfo.xcprivacy'] }
  s.requires_arc = true
  s.swift_version = '5.0'
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386',
  }
end
