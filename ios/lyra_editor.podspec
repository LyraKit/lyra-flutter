Pod::Spec.new do |s|
  s.name             = 'lyra_editor'
  s.version          = '1.0'
  s.summary          = 'The Lyra editor in a Flutter app.'
  s.homepage         = 'https://lyrakit.dev'
  s.license          = { :type => 'Commercial' }
  s.author           = { 'LyraKit' => 'support@lyrakit.dev' }
  s.source           = { :path => '.' }
  s.source_files     = 'lyra_editor/Sources/lyra_editor/**/*.swift'
  s.dependency 'Flutter'
  s.dependency 'webview_flutter_wkwebview'
  s.platform         = :ios, '13.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version    = '5.0'
end
