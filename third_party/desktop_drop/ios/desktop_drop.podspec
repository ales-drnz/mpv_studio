#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html.
# Run `pod lib lint desktop_drop.podspec` to validate before publishing.
#
Pod::Spec.new do |s|
  s.name             = 'desktop_drop'
  s.version          = '0.0.1'
  s.summary          = 'Takes files dropped on the app from another one.'
  s.description      = <<-DESC
Takes files dropped on the app from another one.
                       DESC
  s.homepage         = 'http://example.com'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Your Company' => 'email@example.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'desktop_drop/Sources/desktop_drop/**/*.{h,m,swift}'
  s.dependency 'Flutter'

  s.platform = :ios, '13.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version = '5.0'
end
