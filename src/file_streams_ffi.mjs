import {
  closeSync,
  constants,
  fstatSync,
  fsyncSync,
  ftruncateSync,
  openSync,
  readSync,
  statSync,
  writeSync,
} from "node:fs";
import { BitArray$BitArray, Result$Ok, Result$Error } from "./gleam.mjs";
import { Option$Some } from "../gleam_stdlib/gleam/option.mjs";
import {
  FileAccess$NoAccess,
  FileAccess$Read,
  FileAccess$ReadWrite,
  FileAccess$Write,
} from "./file_streams/file_access.mjs";
import {
  FileOpenMode$isAppend,
  FileOpenMode$isEncoding,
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
import {
  FileStreamError$Eacces,
  FileStreamError$Ebadf,
  FileStreamError$Eexist,
  FileStreamError$Einval,
  FileStreamError$Eio,
  FileStreamError$Eisdir,
  FileStreamError$Emfile,
  FileStreamError$Enfile,
  FileStreamError$Enodev,
  FileStreamError$Enoent,
  FileStreamError$Enospc,
  FileStreamError$Enotdir,
  FileStreamError$Enotsup,
  FileStreamError$Eperm,
  FileStreamError$Erofs,
  FileStreamError$Etxtbsy,
} from "./file_streams/file_stream_error.mjs";

export function file_open(filename, mode) {
  try {
    let size = 0;

    try {
      const stats = statSync(filename);

      // Return an error if the filename is a directory
      if (stats.isDirectory()) {
        return Result$Error(FileStreamError$Eisdir());
      }

      // Store size of the file if it exists so that seeks done relative to the
      // end of the file are possible
      size = stats.size;
    } catch {}

    // Read relevant settings from the mode
    mode = mode.toArray();
    let mode_read = mode.some((mode) => FileOpenMode$isRead(mode));
    let mode_write = mode.some((mode) => FileOpenMode$isWrite(mode));
    let mode_append = mode.some((mode) => FileOpenMode$isAppend(mode));

    // Append implies write
    mode_write ||= mode_append;

    // Default to read
    if (!mode_read && !mode_write) {
      mode_read = true;
    }

    // Text encodings are not supported on JavaScript
    if (mode.some(FileOpenMode$isEncoding)) {
      return Result$Error(FileStreamError$Enotsup());
    }

    // Determine the flags to open the file with. These match the flags Erlang
    // uses, notably the file is only truncated when it is opened for writing
    // without also being opened for reading or appending.
    const { O_RDONLY, O_WRONLY, O_RDWR, O_CREAT, O_TRUNC, O_APPEND } =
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

    // Open the file
    const fd = openSync(filename, flags);

    const io_device = {
      fd,
      position: 0,
      size,
      mode_append,
    };

    return Result$Ok(io_device);
  } catch (e) {
    return Result$Error(map_error(e));
  }
}

// A closed file stream has its fd set to -1 by `file_close()`. Operations on a
// closed file stream return `Einval`, which matches Erlang's behavior for a
// closed raw file stream.
function is_closed(io_device) {
  return io_device.fd === -1;
}

export function file_read(io_device, byte_count) {
  if (is_closed(io_device)) {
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
    const position = io_device.mode_append
      ? io_device.size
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

    // Update the file's size and position depending if it is in append mode.
    // Appending moves the position to the end of the file, which matches
    // Erlang.
    if (io_device.mode_append) {
      io_device.size += bytes_written;
      io_device.position = io_device.size;
    } else {
      io_device.position += bytes_written;
      if (io_device.position > io_device.size) {
        io_device.size = io_device.position;
      }
    }

    // Check for an incomplete write
    if (bytes_written !== data.byteSize) {
      return RawResult$Error(FileStreamError$Enospc());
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

  let new_position = location.offset;
  if (Location$isEof(location)) {
    new_position += io_device.size;
  } else if (Location$isCur(location)) {
    new_position += io_device.position;
  }

  if (new_position < 0) {
    return Result$Error(FileStreamError$Einval());
  }

  io_device.position = new_position;

  return Result$Ok(io_device.position);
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

function check_access(stats) {
  let read, write;

  let { S_IRUSR, S_IWUSR, S_IRGRP, S_IWGRP, S_IROTH, S_IWOTH } = constants;
  let mode = stats.mode;

  // On Windows there are no POSIX user and group IDs, and the mode's owner bits
  // reflect the file's read-only attribute. This matches Erlang on Windows.
  const proc = globalThis.process;
  if (
    typeof proc?.geteuid !== "function" ||
    typeof proc?.getegid !== "function" ||
    stats.uid === proc.geteuid()
  ) {
    read = (mode & S_IRUSR) !== 0;
    write = (mode & S_IWUSR) !== 0;
  } else if (stats.gid === proc.getegid()) {
    read = (mode & S_IRGRP) !== 0;
    write = (mode & S_IWGRP) !== 0;
  } else {
    read = (mode & S_IROTH) !== 0;
    write = (mode & S_IWOTH) !== 0;
  }

  if (read && write) {
    return FileAccess$ReadWrite();
  }

  if (read) {
    return FileAccess$Read();
  }

  if (write) {
    return FileAccess$Write();
  }

  return FileAccess$NoAccess();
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
      Option$Some(check_access(stats)),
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

    // Keep the cached size in sync so that later seeks relative to the end of
    // the file and appends use the new size
    io_device.size = io_device.position;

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
  return RawReadResult$Error(FileStreamError$Enotsup());
}

export function io_get_line(_io_device) {
  return RawReadResult$Error(FileStreamError$Enotsup());
}

export function io_get_chars(_io_device, _count) {
  return RawReadResult$Error(FileStreamError$Enotsup());
}

export function io_put_chars(_io_device, _char_data) {
  return Result$Error(FileStreamError$Enotsup());
}

export function io_setopts(_io_device, _opts) {
  return RawResult$Error(FileStreamError$Enotsup());
}

function map_error(error) {
  switch (error.code) {
    case "EACCES":
      return FileStreamError$Eacces();
    case "EBADF":
      return FileStreamError$Ebadf();
    case "EEXIST":
      return FileStreamError$Eexist();
    case "EISDIR":
      return FileStreamError$Eisdir();
    case "EMFILE":
      return FileStreamError$Emfile();
    case "ENOENT":
      return FileStreamError$Enoent();
    case "ENOTDIR":
      return FileStreamError$Enotdir();
    case "ENOSPC":
      return FileStreamError$Enospc();
    case "EPERM":
      return FileStreamError$Eperm();
    case "EROFS":
      return FileStreamError$Erofs();
    case "EIO":
      return FileStreamError$Eio();
    case "ENODEV":
      return FileStreamError$Enodev();
    case "ETXTBSY":
      return FileStreamError$Etxtbsy();
    case "EINVAL":
      return FileStreamError$Einval();
    case "ENFILE":
      return FileStreamError$Enfile();
    case undefined:
      throw `Undefined error code for error: ${error}`;
    default:
      throw `Unrecognized error code: ${error.code}`;
  }
}
