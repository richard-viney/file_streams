import gleam/option.{type Option}

import file_streams/file_access.{type FileAccess}
import file_streams/file_type.{type FileType}

/// The info that can be obtained for a file stream with
/// [`file_stream.read_file_info()`](./file_stream.html#read_file_info).
///
/// On Windows, the fields that are specific to Unix hold placeholder values:
/// `uid` and `gid` are always 0, `mode` and `access` are based on the file's
/// read-only attribute, and on Erlang `inode` and `minor_device` are also
/// always 0.
///
pub type FileInfo {
  FileInfo(
    /// The size of the file in bytes.
    size: Option(Int),
    /// The type of the file.
    type_: Option(FileType),
    /// The access the current process has to the file. This is worked out
    /// from the file's owner, group, and other permission bits, using the
    /// process's effective user and group IDs. Other ways of getting access
    /// aren't taken into account, such as running as root, supplementary
    /// groups, and ACLs.
    ///
    /// This is `None` on Deno if the `--allow-sys` permission hasn't been
    /// granted, because it's needed to get the process's user and group IDs.
    access: Option(FileAccess),
    /// The time the file was last read, in whole seconds since the Unix epoch.
    atime: Option(Int),
    /// The time the file was last written, in whole seconds since the Unix
    /// epoch.
    mtime: Option(Int),
    /// The time the file's metadata was last changed, in whole seconds since
    /// the Unix epoch. On Erlang on Windows, this is the file's creation time
    /// instead.
    ctime: Option(Int),
    /// The file's permissions as the sum of the Unix permission bits, which
    /// may also include bits for the file's type.
    mode: Option(Int),
    /// The number of hard links to the file.
    links: Option(Int),
    /// The ID of the device that holds the file system the file is on, i.e.
    /// `st_dev`.
    major_device: Option(Int),
    /// The device ID if the file is a character or block device, i.e.
    /// `st_rdev`.
    minor_device: Option(Int),
    /// The file's inode number.
    inode: Option(Int),
    /// The ID of the user who owns the file.
    uid: Option(Int),
    /// The ID of the group that owns the file.
    gid: Option(Int),
  )
}
