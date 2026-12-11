// `TestFolderWatcher` — the one `FolderWatcher` of a test process.
//
// An app process uses ONE `FolderWatcher`: each watcher has its own FSEvents
// stream, and the system can refuse a stream when a process has too many
// (FolderWatch, "One watcher for each process"). The library makes no
// watcher: the host gives its watcher to the files capability and to the
// Router. A test process is the host of its tests, thus it also uses one
// watcher. The helper stands in the `MultitoolTestSupport` product, thus the
// unit test target and the nested `IntegrationTests` package take the same
// watcher. A test that gives the events itself makes a watcher over a fake
// FSEvents service (`FolderWatchTestSupport`) in its place.
//
// The unit tests give the files capability `FilesFolderWatch.none`, and not
// this watcher, unless they test the watch of the disk. A real FSEvents stream
// for each case made the suites that start a files capability about ten times
// slower when the whole suite runs: `EditContentReadRuleTests` took 89 s with
// the stream and 9.7 s with none, and a time limit counts that wait
// (task ^h6csb4t). The integration package keeps the real watch.

import FolderWatch
import FoundationModelsMultitool

/// The one folder watcher of the test process.
public enum TestFolderWatcher {

    /// The watcher that each test gives to the files capability and to the
    /// Router, when the test does not give the events itself.
    public static let shared = FolderWatcher()
}

extension FilesFolderWatch {

    /// The watch of the session folder with ``TestFolderWatcher/shared``, the
    /// one folder watcher of the test process. A test gives it to
    /// `withFiles(root:deniedPaths:folderWatch:)` and to `FilesCapability`.
    public static let testProcessWatcher = FilesFolderWatch.watcher(TestFolderWatcher.shared)
}
