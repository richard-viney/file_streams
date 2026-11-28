import {
  closeSync,
  constants,
  fstatSync,
  fsyncSync,
  ftruncateSync,
  openSync,
  readSync,
  writeSync,
} from "node:fs";
import { BitArray$BitArray, Result$Ok, Result$Error } from "./gleam.mjs";
import { Option$None, Option$Some } from "../gleam_stdlib/gleam/option.mjs";
import {
  FileAccess$NoAccess,
  FileAccess$Read,
  FileAccess$ReadWrite,
  FileAccess$Write,
} from "./file_streams/file_access.mjs";
import {
  FileOpenMode$isAppend,
  FileOpenMode$isEncoding,
  FileOpenMode$isExclusive,
  FileOpenMode$isRead,
  FileOpenMode$isWrite,
} from "./file_streams/file_open_mode.mjs";
import {
  FileType$Device,
  FileType$Directory,
  FileType$Other,
  FileType$Regular,
  FileType$Symlink,
} from "./file_streams/file_type.mjs";
import {
  Location$isCur,
  Location$isEof,
} from "./file_streams/internal/raw_location.mjs";
import {
  RawResult$Error,
  RawResult$Ok,
} from "./file_streams/internal/raw_result.mjs";
import {
  RawReadResult$Eof,
  RawReadResult$Error,
  RawReadResult$Ok,
} from "./file_streams/internal/raw_read_result.mjs";
import * as file_stream_error from "./file_streams/file_stream_error.mjs";

const { FileStreamError$Einval, FileStreamError$Eio, FileStreamError$Eisdir } =
  file_stream_error;

export function file_open(filename, mode) {
  mode = mode.toArray();

  // Text encodings are not supported on JavaScript
  if (mode.some(FileOpenMode$isEncoding)) {
    return Result$Error(file_stream_error.FileStreamError$Enotsup());
  }

  // Read relevant settings from the mode. Append and exclusive both imply
  // write, which matches Erlang.
  let mode_read = mode.some(FileOpenMode$isRead);
  const mode_append = mode.some(FileOpenMode$isAppend);
  const mode_exclusive = mode.some(FileOpenMode$isExclusive);
  const mode_write =
    mode.some(FileOpenMode$isWrite) || mode_append || mode_exclusive;

  // Default to read
  if (!mode_read && !mode_write) {
    mode_read = true;
  }

  // Determine the flags to open the file with. These match the flags Erlang
  // uses, notably the file is only truncated when it is opened for writing
  // without also being opened for reading or appending.
  const { O_RDONLY, O_WRONLY, O_RDWR, O_CREAT, O_TRUNC, O_APPEND, O_EXCL } =
    constants;

  let flags;
  if (mode_read && mode_write) {
    flags = O_RDWR;
  } else if (mode_write) {
    flags = O_WRONLY;
  } else {
    flags = O_RDONLY;
  }

  if (mode_write) {
    flags |= O_CREAT;

    if (!mode_read && !mode_append) {
      flags |= O_TRUNC;
    }
  }

  if (mode_append) {
    flags |= O_APPEND;
  }

  if (mode_exclusive) {
    flags |= O_EXCL;
  }

  let fd;
  try {
    fd = openSync(filename, flags);
  } catch (e) {
    return Result$Error(map_error(e));
  }

  // Opening a directory for reading succeeds on some platforms, so return an
  // error for it, which matches Erlang
  try {
    if (fstatSync(fd).isDirectory()) {
      closeSync(fd);
      return Result$Error(FileStreamError$Eisdir());
    }
  } catch (e) {
    try {
      closeSync(fd);
    } catch {}

    return Result$Error(map_error(e));
  }

  const io_device = {
    fd,
    position: 0,
    mode_append,
  };

  return Result$Ok(io_device);
}

// A closed file stream has its fd set to -1 by `file_close()`. Operations on a
// closed file stream return `Einval`, which matches Erlang's behavior for a
// closed file stream.
function is_closed(io_device) {
  return io_device.fd === -1;
}

// Returns the current size of the file. This is read every time it's needed
// rather than being cached so that changes to the file made through other file
// streams and processes are seen, which matches Erlang.
function file_size(io_device) {
  return fstatSync(io_device.fd).size;
}

export function file_read(io_device, byte_count) {
  if (is_closed(io_device)) {
    return RawReadResult$Error(FileStreamError$Einval());
  }

  if (!Number.isInteger(byte_count) || byte_count < 0) {
    return RawReadResult$Error(FileStreamError$Einval());
  }

  try {
    // Reading zero bytes always succeeds
    if (byte_count === 0) {
      return RawReadResult$Ok(BitArray$BitArray(new Uint8Array()));
    }

    // Read bytes at the current position
    let buffer = new Uint8Array(byte_count);
    const bytes_read = readSync(
      io_device.fd,
      buffer,
      0,
      byte_count,
      io_device.position,
    );

    // Advance the current position
    io_device.position += bytes_read;

    // Return eof if nothing was read
    if (bytes_read === 0) {
      return RawReadResult$Eof();
    }

    // Convert result to a BitArray
    let final_buffer = buffer;
    if (bytes_read < byte_count) {
      final_buffer = buffer.slice(0, bytes_read);
    }
    const bit_array = BitArray$BitArray(final_buffer);

    return RawReadResult$Ok(bit_array);
  } catch (e) {
    return RawReadResult$Error(map_error(e));
  }
}

export function file_write(io_device, data) {
  if (is_closed(io_device)) {
    return RawResult$Error(FileStreamError$Einval());
  }

  try {
    // In append mode the file is opened with `O_APPEND` so the data is always
    // written at the end of the file. The size of the file is used as the
    // position so that the position of the file stream can be updated, which
    // matches Erlang.
    const position = io_device.mode_append
      ? file_size(io_device)
      : io_device.position;

    let buffer = data.rawBuffer;
    if (data.bitOffset !== 0) {
      buffer = new Uint8Array(data.byteSize);
      for (let i = 0; i < data.byteSize; i++) {
        buffer[i] = data.byteAt(i);
      }
    }

    // Write data to the file
    const bytes_written = writeSync(
      io_device.fd,
      buffer,
      0,
      buffer.length,
      position,
    );

    io_device.position = position + bytes_written;

    // Check for an incomplete write
    if (bytes_written !== data.byteSize) {
      return RawResult$Error(file_stream_error.FileStreamError$Enospc());
    }

    return RawResult$Ok();
  } catch (e) {
    return RawResult$Error(map_error(e));
  }
}

export function file_close(io_device) {
  if (is_closed(io_device)) {
    return RawResult$Error(FileStreamError$Einval());
  }

  try {
    closeSync(io_device.fd);

    io_device.fd = -1;

    return RawResult$Ok();
  } catch (e) {
    return RawResult$Error(map_error(e));
  }
}

export function file_position(io_device, location) {
  if (is_closed(io_device)) {
    return Result$Error(FileStreamError$Einval());
  }

  try {
    let new_position = location.offset;
    if (Location$isEof(location)) {
      new_position += file_size(io_device);
    } else if (Location$isCur(location)) {
      new_position += io_device.position;
    }

    if (new_position < 0) {
      return Result$Error(FileStreamError$Einval());
    }

    io_device.position = new_position;

    return Result$Ok(io_device.position);
  } catch (e) {
    return Result$Error(map_error(e));
  }
}

function check_type(stats) {
  if (stats.isBlockDevice() || stats.isCharacterDevice()) {
    return FileType$Device();
  }

  if (stats.isDirectory()) {
    return FileType$Directory();
  }

  if (stats.isFile()) {
    return FileType$Regular();
  }

  if (stats.isSymbolicLink()) {
    return FileType$Symlink();
  }

  return FileType$Other();
}

// Returns the effective user and group IDs of the process, `null` if the
// platform doesn't have them, i.e. Windows, or `undefined` if they can't be
// read, e.g. on Deno without the `--allow-sys` permission.
function effective_ids() {
  const proc = globalThis.process;
  if (
    typeof proc?.geteuid !== "function" ||
    typeof proc?.getegid !== "function"
  ) {
    return null;
  }

  try {
    return { uid: proc.geteuid(), gid: proc.getegid() };
  } catch {
    return undefined;
  }
}

function check_access(stats) {
  let read, write;

  let { S_IRUSR, S_IWUSR, S_IRGRP, S_IWGRP, S_IROTH, S_IWOTH } = constants;
  let mode = stats.mode;

  const ids = effective_ids();
  if (ids === undefined) {
    return Option$None();
  }

  // On Windows there are no POSIX user and group IDs, and the mode's owner bits
  // reflect the file's read-only attribute. This matches Erlang on Windows.
  if (ids === null || stats.uid === ids.uid) {
    read = (mode & S_IRUSR) !== 0;
    write = (mode & S_IWUSR) !== 0;
  } else if (stats.gid === ids.gid) {
    read = (mode & S_IRGRP) !== 0;
    write = (mode & S_IWGRP) !== 0;
  } else {
    read = (mode & S_IROTH) !== 0;
    write = (mode & S_IWOTH) !== 0;
  }

  if (read && write) {
    return Option$Some(FileAccess$ReadWrite());
  }

  if (read) {
    return Option$Some(FileAccess$Read());
  }

  if (write) {
    return Option$Some(FileAccess$Write());
  }

  return Option$Some(FileAccess$NoAccess());
}

export function file_read_file_info(io_device) {
  if (is_closed(io_device)) {
    return Result$Error(FileStreamError$Einval());
  }

  try {
    let stats = fstatSync(io_device.fd);

    return Result$Ok([
      Option$Some(stats.size),
      Option$Some(check_type(stats)),
      check_access(stats),
      Option$Some(Math.floor(stats.atimeMs / 1000)),
      Option$Some(Math.floor(stats.mtimeMs / 1000)),
      Option$Some(Math.floor(stats.ctimeMs / 1000)),
      Option$Some(stats.mode),
      Option$Some(stats.nlink),
      Option$Some(stats.dev),
      Option$Some(stats.rdev),
      Option$Some(stats.ino),
      Option$Some(stats.uid),
      Option$Some(stats.gid),
    ]);
  } catch (e) {
    return Result$Error(map_error(e));
  }
}

export function file_sync(io_device) {
  if (is_closed(io_device)) {
    return RawResult$Error(FileStreamError$Einval());
  }

  try {
    fsyncSync(io_device.fd);

    return RawResult$Ok();
  } catch (e) {
    return RawResult$Error(map_error(e));
  }
}

export function file_truncate(io_device) {
  if (is_closed(io_device)) {
    return RawResult$Error(FileStreamError$Einval());
  }

  try {
    ftruncateSync(io_device.fd, io_device.position);

    return RawResult$Ok();
  } catch (e) {
    return RawResult$Error(map_error(e));
  }
}

//
// Functions that work with encoded text aren't supported on JavaScript. It
// is likely possible to implement this in future if someone is interested.
//

export function file_read_line(_io_device) {
  return RawReadResult$Error(file_stream_error.FileStreamError$Enotsup());
}

export function io_get_line(_io_device) {
  return RawReadResult$Error(file_stream_error.FileStreamError$Enotsup());
}

export function io_get_chars(_io_device, _count) {
  return RawReadResult$Error(file_stream_error.FileStreamError$Enotsup());
}

export function io_put_chars(_io_device, _char_data) {
  return Result$Error(file_stream_error.FileStreamError$Enotsup());
}

export function io_setopts(_io_device, _opts) {
  return RawResult$Error(file_stream_error.FileStreamError$Enotsup());
}

// Converts an exception thrown by the `node:fs` module to a `FileStreamError`.
// Error codes that have a matching `FileStreamError` variant are converted to
// it, other error codes become `Eio`, and errors that don't have an error code,
// such as those caused by an invalid argument, become `Einval`.
//
function map_error(error) {
  const code = error?.code;

  if (typeof code === "string" && /^E[A-Z0-9]+$/.test(code) && code !== "EOF") {
    const constructor =
      file_stream_error[`FileStreamError$E${code.slice(1).toLowerCase()}`];

    return constructor === undefined ? FileStreamError$Eio() : constructor();
  }

  return FileStreamError$Einval();
}
