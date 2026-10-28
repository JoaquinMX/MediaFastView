import Cocoa
import FlutterMacOS

private final class VideoPreparationProgressStreamHandler: NSObject,
    FlutterStreamHandler {
  private var eventSink: FlutterEventSink?

  func onListen(
    withArguments arguments: Any?,
    eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    eventSink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    return nil
  }

  func send(_ payload: [String: Any]) {
    eventSink?(payload)
  }
}

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    // Hosted native tests instantiate their own handlers. Starting Flutter here
    // would run main.dart and open/migrate the user's real application database.
    if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        || NSClassFromString("XCTestCase") != nil {
      super.awakeFromNib()
      return
    }
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    let accessRegistry = SecurityScopedAccessRegistry()

    // Set up bookmark method channel
    let bookmarkChannel = FlutterMethodChannel(name: "com.joaquinmx.media_fast_view/bookmarks",
                                               binaryMessenger: flutterViewController.engine.binaryMessenger)
    let bookmarkHandler = BookmarkHandler(accessRegistry: accessRegistry)
    bookmarkChannel.setMethodCallHandler(bookmarkHandler.handle)

    let thumbnailChannel = FlutterMethodChannel(name: "com.joaquinmx.media_fast_view/thumbnails",
                                                binaryMessenger: flutterViewController.engine.binaryMessenger)
    let videoProgressStreamHandler = VideoPreparationProgressStreamHandler()
    let videoProgressChannel = FlutterEventChannel(
      name: "com.joaquinmx.media_fast_view/videoPreparationProgress",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    videoProgressChannel.setStreamHandler(videoProgressStreamHandler)
    let thumbnailHandler = ThumbnailHandler(accessRegistry: accessRegistry)
    thumbnailHandler.setVisionSessionProgressEmitter { payload in
      DispatchQueue.main.async {
        thumbnailChannel.invokeMethod("visionSessionUpdate", arguments: payload)
      }
    }
    thumbnailHandler.setVideoPreparationProgressEmitter { payload in
      DispatchQueue.main.async {
        videoProgressStreamHandler.send(payload)
      }
    }
    thumbnailChannel.setMethodCallHandler(thumbnailHandler.handle)

    let similarMediaChannel = FlutterMethodChannel(
      name: "media_fast_view/similar_media",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    let similarMediaHandler = SimilarMediaHandler(accessRegistry: accessRegistry)
    similarMediaChannel.setMethodCallHandler(similarMediaHandler.handle)

    let peopleAnalysisChannel = FlutterMethodChannel(
      name: "media_fast_view/people_analysis",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    let peopleAnalysisHandler = PeopleAnalysisHandler(accessRegistry: accessRegistry)
    peopleAnalysisChannel.setMethodCallHandler(peopleAnalysisHandler.handle)

    super.awakeFromNib()
  }
}
