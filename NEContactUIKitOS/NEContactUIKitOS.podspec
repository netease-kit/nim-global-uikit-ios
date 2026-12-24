require_relative "../PodConfigs/config_podspec.rb"

Pod::Spec.new do |spec|
  spec.name         = "NEContactUIKitOS"
  spec.version      = YXOSConfig.uikit_version
  spec.summary      = "NE Contact UIKit Overseas"
  spec.homepage     = YXOSConfig.homepage
  spec.license      = YXOSConfig.license
  spec.author       = YXOSConfig.author
  spec.ios.deployment_target = YXOSConfig.deployment_target
  spec.swift_version = YXOSConfig.swift_version

  spec.source = { :git => YXOSConfig.source_repo, :tag => YXOSConfig.uikit_version }
  spec.source_files = ["NEContactUIKitOS/Classes/**/*.swift"]
  spec.dependency "NEChatCoreKitOS", YXOSConfig.corekit_version


  YXOSConfig.pod_target_xcconfig(spec)
end
