require_relative "../PodConfigs/config_podspec.rb"

Pod::Spec.new do |spec|
  spec.name         = "NEChatCoreKitOS"
  spec.version      = YXOSConfig.corekit_version
  spec.summary      = "Netease Yunxin IM UIKit Overseas Core Kit"
  spec.homepage     = YXOSConfig.homepage
  spec.license      = YXOSConfig.license
  spec.author       = YXOSConfig.author
  spec.ios.deployment_target = YXOSConfig.deployment_target
  spec.swift_version = YXOSConfig.swift_version

  spec.source = { :git => YXOSConfig.source_repo, :tag => YXOSConfig.uikit_version }

  # FCS variants leave third-party versions unpinned only for customer-provided
  # dependencies in FCS_Special; the normal FCS variant pins the release graph.
  shared = lambda do |sub, fcs, special|
    sub.source_files = [
      "NEChatCoreKitOS/Classes/**/*.swift",
    ]
    sub.resources = ["Assets/**/*"]
    sub.frameworks = "UIKit", "Combine", "Security"
    nimsdk = "NIMSDK_LITE/FCS"
    if special
      sub.dependency nimsdk
      sub.dependency "NIMSDK_LITE/FTS"
      sub.dependency "YXAlog"
      sub.dependency "SDWebImage"
    else
      sub.dependency nimsdk, YXOSConfig.nimsdk_version
      sub.dependency "NIMSDK_LITE/FTS", YXOSConfig.nimsdk_version
      sub.dependency "YXAlog", YXOSConfig.yxalog_version
      sub.dependency "SDWebImage", YXOSConfig.sdwebimage_version
    end
  end

  spec.subspec 'FCS' do |fcs|
    shared.call(fcs, true, false)
  end

  spec.subspec 'FCS_Special' do |fcs|
    shared.call(fcs, true, true)
  end

  spec.default_subspecs = 'FCS'

  YXOSConfig.pod_target_xcconfig(spec)
end
