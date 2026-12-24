import Foundation
import NIMSDK

/// NIMSDK setup entry point; the Demo provides the AppKey.
@MainActor
public enum NEChatSDK {
  public static func setup(appKey: String, regionRaw: Int = 2, apnsCertificateName: String? = nil) {
    let config = NIMSDKConfig.shared()
    config.fetchAttachmentAutomaticallyAfterReceiving = NESettingsStore.shared.autoDownloadAttachments
    config.shouldSyncUnreadCount = true
    config.maximumLogDays = 7
    config.shouldConsiderRevokedMessageUnreadCount = true

    let option = NIMSDKOption(appKey: appKey)
    option.apnsCername = apnsCertificateName
    // NIMAppServiceRegionSG is the Objective-C spelling; Swift imports it as raw value 2.
    option.appServiceRegion = NIMAppServiceRegion(rawValue: regionRaw) ?? NIMAppServiceRegion(rawValue: 2)!
    let v2Option = V2NIMSDKOption()
    NIMSDK.shared().register(withOptionV2: option, v2Option: v2Option)
  }
}
