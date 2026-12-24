import Foundation
import NERtcCallKit
import NERtcCallUIKit

enum NECallService {
  static func setup(appKey: String) {
    let setup = NESetupConfig()
    setup.appkey = appKey
    NECallEngine.sharedInstance().setup(setup)
    NECallEngine.sharedInstance().setTimeout(30)

    let uiConfig = NECallUIKitConfig()
    uiConfig.appKey = appKey
    uiConfig.config = setup
    NERtcCallUIKit.sharedInstance().setup(with: uiConfig)
  }

  static func call(accountId: String, name: String, avatar: String?, video: Bool) {
    let param = NEUICallParam()
    param.remoteUserAccid = accountId
    param.remoteShowName = name
    param.remoteAvatar = avatar ?? ""
    param.callType = video ? .video : .audio
    NERtcCallUIKit.sharedInstance().call(with: param)
  }
}
