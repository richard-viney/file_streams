/// The access the current process has to a file, as returned in
/// [`FileInfo`](./file_info.html#FileInfo).
///
pub type FileAccess {
  /// The file can be read but not written.
  Read

  /// The file can be written but not read.
  Write

  /// The file can be both read and written.
  ReadWrite

  /// The file can be neither read nor written.
  NoAccess
}
