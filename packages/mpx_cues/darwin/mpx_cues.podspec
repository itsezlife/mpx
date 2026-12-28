Pod::Spec.new do |s|
  s.name             = 'mpx_cues'
  s.version          = '0.0.1'
  s.summary          = 'Native side of mpx_cues: short samples and haptics.'
  s.description      = 'The iOS and macOS side of mpx_cues: a prepared system player for each voice of a sample, and on iOS the system\'s haptic generators.'
  s.homepage         = 'https://github.com/itsezlife/mpx'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'mpx' => 'noreply@example.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.ios.dependency 'Flutter'
  s.osx.dependency 'FlutterMacOS'
  # The arbiter's list of what sounds.
  s.dependency 'mpx_core'
  # iOS 15 and macOS 12 are the set's floor (spec, minimum versions).
  s.ios.deployment_target = '15.0'
  s.osx.deployment_target = '12.0'
  s.frameworks = 'AVFoundation'
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386',
  }
  s.swift_version = '5.0'
end
