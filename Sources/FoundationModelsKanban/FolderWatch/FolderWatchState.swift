import Darwin
import Foundation

/// The state of one watched folder: whether an event proved that the FSEvents stream gives the events of the folder.
///
/// The system can start a stream that gives no events for some seconds, or for a much longer time, and it does not tell
/// this. Thus a folder is live only after an event of the folder itself came. A time limit proves nothing.
///
/// To cause that event, the watcher writes a marker: it sets the mode of the folder to the mode that the folder has
/// (`chmod`). **This is a write to a folder of the user.** It makes no file, and the mode and the modification time stay
/// the same. It changes the status change time (`ctime`) of the folder, and each other program that watches the folder
/// gets an event. The watcher reads the mode directly before it writes it: when a person changes the mode between the
/// two calls, the marker puts the old mode back. The watcher writes no marker to a folder that is live.
public enum FolderWatchState: Hashable, Sendable {
    /// No event proved the stream yet, so a change of the folder can be lost. The value tells why the watcher cannot
    /// write its marker, or is `nil` when the watcher wrote the marker, or writes it soon, and waits for the event.
    ///
    /// The stream still watches the folder in this state, and each event that comes is used. For example, the watcher
    /// cannot write the marker of a folder of a different owner, but the stream can give the events of that folder.
    case notWatched(FolderMarkerFailure?)

    /// An event of the folder came from the running stream. At that event, the receiver compared the folder with its
    /// known state, so it also has the changes from before the event.
    case live
}

/// The reason why the watcher cannot write the marker of a folder, for example a folder of a different owner or a
/// read-only volume.
public struct FolderMarkerFailure: Error, Hashable, Sendable, CustomStringConvertible {
    /// The error number of the system call, for example `EPERM`.
    public let code: Int32

    /// Makes a failure.
    ///
    /// - Parameter code: The error number of the system call.
    public init(code: Int32) {
        self.code = code
    }

    /// The message of the system for ``code``, for example "Operation not permitted".
    public var description: String {
        String(cString: strerror(code))
    }
}

/// Who can use a folder: its mode, its owner, and its group.
struct FolderAccess: Hashable, Sendable {
    /// The bits of the mode of a file that `chmod` writes: the permissions, and the set-user-ID, set-group-ID, and
    /// sticky bits.
    private static let writtenModeBits = mode_t(S_ISUID | S_ISGID | S_ISVTX | S_IRWXU | S_IRWXG | S_IRWXO)

    /// The mode, as `chmod` writes it.
    let mode: mode_t

    /// The id of the owner.
    let owner: uid_t

    /// The id of the group.
    let group: gid_t

    /// Reads the access of a folder.
    ///
    /// - Parameter path: The path of the folder.
    /// - Throws: ``FolderMarkerFailure`` when the folder cannot be read, for example because it is not there.
    init(ofFolderAt path: String) throws(FolderMarkerFailure) {
        var status = stat()
        guard stat(path, &status) == 0 else {
            throw FolderMarkerFailure(code: errno)
        }
        mode = status.st_mode & Self.writtenModeBits
        owner = status.st_uid
        group = status.st_gid
    }
}

/// The pauses between the markers of a folder that is not live.
///
/// The first pause is ``first``, and each next pause is two times longer, with no end. Thus a stream that starts late is
/// found soon, and the cost of a stream that never gives an event goes to zero: one hour after the start, 17 markers are
/// written, and the pause is 55 minutes (3276.8 s). One day after the start, 21 markers are written, and the pause is
/// 14.6 hours (52428.8 s).
enum MarkerPause {
    /// The first pause: the time that FSEvents collects events before it gives a group
    /// (``SystemFolderEvents/groupingLatency``). The event of a marker cannot come earlier.
    static let first = Duration.seconds(SystemFolderEvents.groupingLatency)

    /// Gives the pause after a marker.
    ///
    /// - Parameter marker: The number of markers before this marker.
    /// - Returns: The pause.
    static func pause(afterMarker marker: Int) -> Duration {
        first * (1 << marker)
    }
}
