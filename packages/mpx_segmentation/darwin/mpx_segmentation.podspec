Pod::Spec.new do |s|
  s.name             = 'mpx_segmentation'
  s.version          = '0.0.1'
  s.summary          = 'Native side of mpx_segmentation.'
  s.description      = 'Native side of mpx_segmentation: the subjects of a still, found by the system.'
  s.homepage         = 'https://github.com/itsezlife/mpx'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'mpx' => 'noreply@example.com' }
  s.source           = { :path => '.' }
  # The same sources the Swift package builds.
  s.source_files     = 'mpx_segmentation/Sources/mpx_segmentation/**/*.swift'
  s.ios.dependency 'Flutter'
  s.osx.dependency 'FlutterMacOS'
  # iOS 15 and macOS 12 are the set's floor (spec, minimum versions); the
  # model itself needs iOS 17 or macOS 14, checked at run time.
  s.ios.deployment_target = '15.0'
  s.osx.deployment_target = '12.0'
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386',
  }
  s.swift_version = '5.0'
end
