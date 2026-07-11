/// The type of a file, as returned in [`FileInfo`](./file_info.html#FileInfo).
///
pub type FileType {
  /// A block or character device.
  Device

  /// A directory.
  Directory

  /// Some other type of file, e.g. a FIFO or socket.
  Other

  /// A regular file.
  Regular

  /// A symbolic link.
  Symlink
}
