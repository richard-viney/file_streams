import file_streams/file_access
import file_streams/file_open_mode
import file_streams/file_stream
import file_streams/file_stream_error
import file_streams/file_type
@target(erlang)
import file_streams/text_encoding
import gleam/bit_array
import gleam/int
import gleam/option
import gleam/string
import gleeunit
import simplifile

const tmp_file_name = "file_streams.test"

pub fn main() {
  gleeunit.main()
}

pub fn open_missing_file_test() {
  assert file_stream.open_read("missing_file.txt")
    == Error(file_stream_error.Enoent)
}

pub fn open_directory_test() {
  assert file_stream.open_read("src") == Error(file_stream_error.Eisdir)
}

pub fn read_ints_and_floats_test() {
  assert simplifile.write_bits(
      tmp_file_name,
      bit_array.concat([
        <<-100:int-size(8), 200:int-size(8)>>,
        // 16-bit integers
        <<
          -3000:little-int-size(16), -3000:big-int-size(16),
          10_000:little-int-size(16), 10_000:big-int-size(16),
        >>,
        // 32-bit integers
        <<
          -300_000:little-int-size(32), -300_000:big-int-size(32),
          1_000_000:little-int-size(32), 1_000_000:big-int-size(32),
        >>,
        // 64-bit integers
        <<
          9_007_199_254_740_991:little-int-size(64),
          9_007_199_254_740_991:big-int-size(64),
        >>,
        // 32-bit and 64-bit floats
        <<
          1.5:little-float-size(32), 1.5:big-float-size(32),
          2.5:little-float-size(64), 2.5:big-float-size(64),
        >>,
        // 64-bit floats read with read_list()
        <<
          1.0:little-float-size(64), 2.0:little-float-size(64),
          3.0:little-float-size(64),
        >>,
      ]),
    )
    == Ok(Nil)

  let assert Ok(stream) =
    file_stream.open(tmp_file_name, [file_open_mode.Read, file_open_mode.Raw])

  assert file_stream.read_int8(stream) == Ok(-100)

  assert file_stream.read_uint8(stream) == Ok(200)

  assert file_stream.read_int16_le(stream) == Ok(-3000)
  assert file_stream.read_int16_be(stream) == Ok(-3000)

  assert file_stream.read_uint16_le(stream) == Ok(10_000)
  assert file_stream.read_uint16_be(stream) == Ok(10_000)

  assert file_stream.read_int32_le(stream) == Ok(-300_000)
  assert file_stream.read_int32_be(stream) == Ok(-300_000)

  assert file_stream.read_uint32_le(stream) == Ok(1_000_000)
  assert file_stream.read_uint32_be(stream) == Ok(1_000_000)

  assert file_stream.read_uint64_le(stream) == Ok(9_007_199_254_740_991)
  assert file_stream.read_uint64_be(stream) == Ok(9_007_199_254_740_991)

  assert file_stream.read_float32_le(stream) == Ok(1.5)
  assert file_stream.read_float32_be(stream) == Ok(1.5)

  assert file_stream.read_float64_le(stream) == Ok(2.5)
  assert file_stream.read_float64_be(stream) == Ok(2.5)

  assert file_stream.read_list(stream, file_stream.read_float64_le, 2)
    == Ok([1.0, 2.0])

  assert file_stream.position(stream, file_stream.BeginningOfFile(83)) == Ok(83)
  assert file_stream.read_bytes_exact(stream, 0) == Ok(<<>>)

  assert file_stream.close(stream) == Ok(Nil)
  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

pub fn read_bytes_exact_test() {
  assert simplifile.write(tmp_file_name, "Test") == Ok(Nil)

  let assert Ok(stream) = file_stream.open_read(tmp_file_name)

  assert file_stream.read_bytes_exact(stream, 2) == Ok(<<"Te":utf8>>)
  assert file_stream.read_bytes_exact(stream, 3) == Error(file_stream_error.Eof)

  assert file_stream.close(stream) == Ok(Nil)
  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

pub fn read_remaining_bytes_test() {
  assert simplifile.write(tmp_file_name, string.repeat("Test", 50_000))
    == Ok(Nil)

  let assert Ok(stream) = file_stream.open_read(tmp_file_name)
  let assert Ok(_) = file_stream.read_bytes_exact(stream, 100_000)

  let assert Ok(remaining_bytes) = file_stream.read_remaining_bytes(stream)

  assert bit_array.to_string(remaining_bytes)
    == Ok(string.repeat("Test", 25_000))

  assert file_stream.close(stream) == Ok(Nil)
  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

pub fn position_test() {
  assert simplifile.write(tmp_file_name, "Test1234") == Ok(Nil)

  let assert Ok(stream) = file_stream.open_read(tmp_file_name)

  assert file_stream.read_bytes_exact(stream, 2) == Ok(<<"Te":utf8>>)

  assert file_stream.position(stream, file_stream.CurrentLocation(-2)) == Ok(0)
  assert file_stream.position(stream, file_stream.CurrentLocation(-2))
    == Error(file_stream_error.Einval)
  assert file_stream.read_bytes_exact(stream, 2) == Ok(<<"Te":utf8>>)

  assert file_stream.position(stream, file_stream.BeginningOfFile(4)) == Ok(4)
  assert file_stream.read_bytes_exact(stream, 4) == Ok(<<"1234":utf8>>)

  assert file_stream.position(stream, file_stream.EndOfFile(-2)) == Ok(6)
  assert file_stream.read_bytes_exact(stream, 2) == Ok(<<"34":utf8>>)

  assert file_stream.position(stream, file_stream.EndOfFile(10)) == Ok(18)
  assert file_stream.read_bytes_exact(stream, 1) == Error(file_stream_error.Eof)

  assert file_stream.position(stream, file_stream.BeginningOfFile(-100))
    == Error(file_stream_error.Einval)
  assert file_stream.position(stream, file_stream.CurrentLocation(-100))
    == Error(file_stream_error.Einval)
  assert file_stream.position(stream, file_stream.BeginningOfFile(6)) == Ok(6)
  assert file_stream.read_bytes_exact(stream, 2) == Ok(<<"34":utf8>>)

  assert file_stream.close(stream) == Ok(Nil)
  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

/// Test reading and writing in the same file stream.
///
pub fn read_write_test() {
  let assert Ok(stream) =
    file_stream.open(tmp_file_name, [
      file_open_mode.Read,
      file_open_mode.Write,
      file_open_mode.Raw,
    ])

  assert file_stream.write_bytes(stream, <<"Test1234":utf8>>) == Ok(Nil)

  assert file_stream.position(stream, file_stream.CurrentLocation(-4)) == Ok(4)
  assert file_stream.read_bytes(stream, 4) == Ok(<<"1234":utf8>>)
  assert file_stream.write_bytes(stream, <<"5678":utf8>>) == Ok(Nil)
  assert file_stream.position(stream, file_stream.BeginningOfFile(14)) == Ok(14)
  assert file_stream.write_bytes(stream, <<"9":utf8>>) == Ok(Nil)

  assert file_stream.close(stream) == Ok(Nil)

  assert simplifile.read(tmp_file_name) == Ok("Test12345678\u{0}\u{0}9")
  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

pub fn append_test() {
  assert simplifile.write(tmp_file_name, "Test1234") == Ok(Nil)

  let assert Ok(stream) =
    file_stream.open(tmp_file_name, [
      file_open_mode.Append,
      file_open_mode.Read,
      file_open_mode.Write,
      file_open_mode.Raw,
    ])

  assert file_stream.write_bytes(stream, <<"5678">>) == Ok(Nil)
  assert file_stream.position(stream, file_stream.BeginningOfFile(0)) == Ok(0)
  assert file_stream.read_bytes(stream, 4) == Ok(<<"Test">>)
  assert file_stream.write_bytes(stream, <<"9">>) == Ok(Nil)
  assert file_stream.close(stream) == Ok(Nil)

  assert simplifile.read(tmp_file_name) == Ok("Test123456789")
  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

@target(erlang)
pub fn read_line_read_chars_test() {
  let assert Ok(stream) = file_stream.open_write(tmp_file_name)

  assert file_stream.write_chars(stream, "Hello\nBoo 👻!\n1🦑234\nLast")
    == Ok(Nil)
  assert file_stream.close(stream) == Ok(Nil)

  let assert Ok(stream) = file_stream.open_read(tmp_file_name)

  assert file_stream.read_line(stream) == Ok("Hello\n")
  assert file_stream.read_line(stream) == Ok("Boo 👻!\n")
  assert file_stream.read_chars(stream, 1) == Error(file_stream_error.Enotsup)
  assert file_stream.close(stream) == Ok(Nil)

  let assert Ok(stream) =
    file_stream.open_read_text(tmp_file_name, text_encoding.Unicode)

  assert file_stream.read_line(stream) == Ok("Hello\n")
  assert file_stream.read_line(stream) == Ok("Boo 👻!\n")
  assert file_stream.read_chars(stream, 1) == Ok("1")
  assert file_stream.read_chars(stream, 2) == Ok("🦑2")
  assert file_stream.read_line(stream) == Ok("34\n")
  assert file_stream.read_chars(stream, 5) == Ok("Last")
  assert file_stream.read_line(stream) == Error(file_stream_error.Eof)

  assert file_stream.close(stream) == Ok(Nil)
  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

@target(erlang)
pub fn read_invalid_utf8_test() {
  let invalid_utf8_bytes = <<0xC3, 0x28>>

  assert simplifile.write_bits(tmp_file_name, invalid_utf8_bytes) == Ok(Nil)

  let assert Ok(stream) = file_stream.open_read(tmp_file_name)

  assert file_stream.read_line(stream)
    == Error(file_stream_error.InvalidUnicode)
  assert file_stream.close(stream) == Ok(Nil)

  let assert Ok(stream) =
    file_stream.open_read_text(tmp_file_name, text_encoding.Unicode)

  assert file_stream.read_line(stream)
    == Error(file_stream_error.NoTranslation(
      text_encoding.Unicode,
      text_encoding.Unicode,
    ))

  // The failed translation closed the file stream
  assert file_stream.close(stream) == Error(file_stream_error.Einval)
  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

@target(erlang)
pub fn read_latin1_test() {
  assert simplifile.write_bits(tmp_file_name, <<0xC3, 0xD4>>) == Ok(Nil)

  let assert Ok(stream) =
    file_stream.open_read_text(tmp_file_name, text_encoding.Latin1)

  assert file_stream.read_bytes(stream, 2) == Ok(<<0xC3, 0xD4>>)
  assert file_stream.position(stream, file_stream.BeginningOfFile(0)) == Ok(0)
  assert file_stream.read_chars(stream, 1) == Ok("Ã")
  assert file_stream.read_line(stream) == Ok("Ô")

  assert file_stream.close(stream) == Ok(Nil)
  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

@target(erlang)
pub fn write_latin1_test() {
  let assert Ok(stream) =
    file_stream.open_write_text(tmp_file_name, text_encoding.Latin1)

  assert file_stream.write_chars(stream, "ÃÔ") == Ok(Nil)
  assert file_stream.close(stream) == Ok(Nil)
  assert simplifile.read_bits(tmp_file_name) == Ok(<<0xC3, 0xD4>>)

  let assert Ok(stream) =
    file_stream.open_write_text(tmp_file_name, text_encoding.Latin1)

  assert file_stream.write_chars(stream, "日本")
    == Error(file_stream_error.NoTranslation(
      text_encoding.Unicode,
      text_encoding.Latin1,
    ))

  // The failed translation closed the file stream
  assert file_stream.close(stream) == Error(file_stream_error.Einval)
  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

@target(erlang)
pub fn read_utf16le_test() {
  assert simplifile.write_bits(tmp_file_name, <<
      0xE5, 0x65, 0x2C, 0x67, 0x9E, 0x8A,
    >>)
    == Ok(Nil)

  let assert Ok(stream) =
    file_stream.open_read_text(
      tmp_file_name,
      text_encoding.Utf16(text_encoding.Little),
    )

  assert file_stream.read_chars(stream, 2) == Ok("日本")
  assert file_stream.read_line(stream) == Ok("語")

  assert file_stream.close(stream) == Ok(Nil)
  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

@target(erlang)
pub fn write_utf16le_test() {
  let assert Ok(stream) =
    file_stream.open_write_text(
      tmp_file_name,
      text_encoding.Utf16(text_encoding.Little),
    )

  assert file_stream.write_chars(stream, "日本語") == Ok(Nil)
  assert file_stream.close(stream) == Ok(Nil)
  assert simplifile.read_bits(tmp_file_name)
    == Ok(<<0xE5, 0x65, 0x2C, 0x67, 0x9E, 0x8A>>)

  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

@target(erlang)
pub fn read_utf32be_test() {
  assert simplifile.write_bits(tmp_file_name, <<
      0x00, 0x01, 0x03, 0x48, 0xFF, 0xFF, 0xFF, 0xFF,
    >>)
    == Ok(Nil)

  let assert Ok(stream) =
    file_stream.open_read_text(
      tmp_file_name,
      text_encoding.Utf32(text_encoding.Big),
    )

  assert file_stream.read_chars(stream, 1) == Ok("𐍈")
  assert file_stream.read_chars(stream, 1)
    == Error(file_stream_error.InvalidUnicode)

  // The failed translation closed the file stream
  assert file_stream.close(stream) == Error(file_stream_error.Einval)
  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

@target(erlang)
pub fn write_utf32be_test() {
  let assert Ok(stream) =
    file_stream.open_write_text(
      tmp_file_name,
      text_encoding.Utf32(text_encoding.Big),
    )

  assert file_stream.write_chars(stream, "𐍈") == Ok(Nil)
  assert file_stream.close(stream) == Ok(Nil)

  assert simplifile.read_bits(tmp_file_name) == Ok(<<0x00, 0x01, 0x03, 0x48>>)
  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

@target(erlang)
pub fn set_encoding_test() {
  let assert Ok(stream) =
    file_stream.open_write_text(tmp_file_name, text_encoding.Latin1)

  assert file_stream.write_chars(stream, "ÃÔ") == Ok(Nil)

  let assert Ok(stream) =
    file_stream.set_encoding(stream, text_encoding.Unicode)

  assert file_stream.write_chars(stream, "👻") == Ok(Nil)
  assert file_stream.close(stream) == Ok(Nil)

  assert simplifile.read_bits(tmp_file_name)
    == Ok(<<0xC3, 0xD4, 0xF0, 0x9F, 0x91, 0xBB>>)
  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

pub fn write_partial_bytes_test() {
  let assert Ok(stream) = file_stream.open_write(tmp_file_name)

  assert file_stream.write_bytes(stream, <<"A", 0:7>>)
    == Error(file_stream_error.Einval)

  assert file_stream.close(stream) == Ok(Nil)
  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

pub fn sync_test() {
  let assert Ok(stream) =
    file_stream.open(tmp_file_name, [
      file_open_mode.Write,
      file_open_mode.Raw,
    ])

  assert file_stream.sync(stream) == Ok(Nil)

  assert file_stream.close(stream) == Ok(Nil)
  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

pub fn read_file_info_raw_test() {
  read_file_info_test_helper([file_open_mode.Read, file_open_mode.Raw])
}

pub fn read_file_info_test() {
  read_file_info_test_helper([file_open_mode.Read])
}

fn read_file_info_test_helper(modes: List(file_open_mode.FileOpenMode)) {
  // Use a non-ASCII message so that the byte size differs from the length
  let message = "Test 👻"
  assert simplifile.write(tmp_file_name, message) == Ok(Nil)

  let assert Ok(stream) = file_stream.open(tmp_file_name, modes)

  let assert Ok(info) = file_stream.read_file_info(stream)
  assert info.type_ == option.Some(file_type.Regular)
  assert info.size
    == option.Some(bit_array.byte_size(bit_array.from_string(message)))
  assert info.access == option.Some(file_access.ReadWrite)
  assert info.links == option.Some(1)

  // Times must be whole seconds since the Unix epoch on all targets
  let assert option.Some(mtime) = info.mtime
  assert mtime > 1_700_000_000
  assert !string.contains(int.to_string(mtime), ".")
  let assert option.Some(atime) = info.atime
  assert !string.contains(int.to_string(atime), ".")
  let assert option.Some(ctime) = info.ctime
  assert !string.contains(int.to_string(ctime), ".")

  assert file_stream.close(stream) == Ok(Nil)

  assert file_stream.read_file_info(stream) == Error(file_stream_error.Einval)

  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

pub fn closed_raw_stream_test() {
  let assert Ok(stream) =
    file_stream.open(tmp_file_name, [
      file_open_mode.Read,
      file_open_mode.Write,
      file_open_mode.Raw,
    ])
  assert file_stream.close(stream) == Ok(Nil)

  assert file_stream.read_bytes(stream, 1) == Error(file_stream_error.Einval)
  assert file_stream.write_bytes(stream, <<1>>)
    == Error(file_stream_error.Einval)
  assert file_stream.position(stream, file_stream.BeginningOfFile(0))
    == Error(file_stream_error.Einval)
  assert file_stream.sync(stream) == Error(file_stream_error.Einval)
  assert file_stream.read_file_info(stream) == Error(file_stream_error.Einval)
  assert file_stream.truncate(stream) == Error(file_stream_error.Einval)
  assert file_stream.close(stream) == Error(file_stream_error.Einval)

  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

pub fn truncate_test() {
  let assert Ok(stream) =
    file_stream.open(tmp_file_name, [
      file_open_mode.Write,
      file_open_mode.Raw,
    ])

  let assert Ok(info) = file_stream.read_file_info(stream)
  assert info.type_ == option.Some(file_type.Regular)
  assert info.size == option.Some(0)

  // Truncating at a position past the end of the file extends it
  let file_size = 4096
  assert file_stream.position(stream, file_stream.BeginningOfFile(file_size))
    == Ok(file_size)
  assert file_stream.truncate(stream) == Ok(Nil)

  let assert Ok(info) = file_stream.read_file_info(stream)
  assert info.size == option.Some(file_size)

  // Truncating at a position before the end of the file shortens it
  assert file_stream.position(stream, file_stream.BeginningOfFile(0)) == Ok(0)
  assert file_stream.truncate(stream) == Ok(Nil)

  let assert Ok(info) = file_stream.read_file_info(stream)
  assert info.size == option.Some(0)

  // Seeks relative to the end of the file use the new size
  assert file_stream.write_bytes(stream, <<"0123456789">>) == Ok(Nil)
  assert file_stream.position(stream, file_stream.BeginningOfFile(4)) == Ok(4)
  assert file_stream.truncate(stream) == Ok(Nil)
  assert file_stream.position(stream, file_stream.EndOfFile(0)) == Ok(4)
  assert file_stream.write_bytes(stream, <<"ab">>) == Ok(Nil)

  assert file_stream.close(stream) == Ok(Nil)
  assert simplifile.read_bits(tmp_file_name) == Ok(<<"0123ab">>)
  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

pub fn truncate_append_test() {
  let assert Ok(stream) =
    file_stream.open(tmp_file_name, [
      file_open_mode.Append,
      file_open_mode.Raw,
    ])

  // Appending moves the position to the end of the file, so truncating here
  // leaves the file unchanged
  assert file_stream.write_bytes(stream, <<"0123456789">>) == Ok(Nil)
  assert file_stream.position(stream, file_stream.CurrentLocation(0)) == Ok(10)
  assert file_stream.truncate(stream) == Ok(Nil)

  let assert Ok(info) = file_stream.read_file_info(stream)
  assert info.size == option.Some(10)

  // Shrink, then check that appends go to the new end of the file
  assert file_stream.position(stream, file_stream.BeginningOfFile(4)) == Ok(4)
  assert file_stream.truncate(stream) == Ok(Nil)
  assert file_stream.write_bytes(stream, <<"ab">>) == Ok(Nil)
  assert file_stream.position(stream, file_stream.CurrentLocation(0)) == Ok(6)

  assert file_stream.close(stream) == Ok(Nil)
  assert simplifile.read_bits(tmp_file_name) == Ok(<<"0123ab">>)
  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

pub fn read_int64_test() {
  assert simplifile.write_bits(tmp_file_name, <<
      -9_007_199_254_740_991:little-int-size(64),
      -9_007_199_254_740_991:big-int-size(64),
    >>)
    == Ok(Nil)

  let assert Ok(stream) = file_stream.open_read(tmp_file_name)

  assert file_stream.read_int64_le(stream) == Ok(-9_007_199_254_740_991)
  assert file_stream.read_int64_be(stream) == Ok(-9_007_199_254_740_991)

  assert file_stream.close(stream) == Ok(Nil)
  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

pub fn read_list_negative_count_test() {
  assert simplifile.write(tmp_file_name, "Test") == Ok(Nil)

  let assert Ok(stream) = file_stream.open_read(tmp_file_name)

  assert file_stream.read_list(stream, file_stream.read_uint8, 0) == Ok([])
  assert file_stream.read_list(stream, file_stream.read_uint8, -1) == Ok([])
  assert file_stream.read_bytes(stream, 4) == Ok(<<"Test">>)

  assert file_stream.close(stream) == Ok(Nil)
  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

pub fn negative_count_test() {
  assert simplifile.write(tmp_file_name, "Test") == Ok(Nil)

  let assert Ok(stream) = file_stream.open_read(tmp_file_name)

  assert file_stream.read_bytes(stream, -1) == Error(file_stream_error.Einval)
  assert file_stream.read_bytes_exact(stream, -1)
    == Error(file_stream_error.Einval)
  assert file_stream.read_chars(stream, -1) == Error(file_stream_error.Einval)
  assert file_stream.read_bytes(stream, 4) == Ok(<<"Test">>)

  assert file_stream.close(stream) == Ok(Nil)
  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

pub fn invalid_filename_test() {
  assert file_stream.open_read("a\u{0}b") == Error(file_stream_error.Einval)

  assert file_stream.open_read(string.repeat("a", 5000))
    == Error(file_stream_error.Enametoolong)
}

/// Opening a file in append mode must not truncate it.
///
pub fn append_existing_file_test() {
  assert simplifile.write(tmp_file_name, "0123") == Ok(Nil)

  let assert Ok(stream) =
    file_stream.open(tmp_file_name, [file_open_mode.Append])
  assert file_stream.write_bytes(stream, <<"ab">>) == Ok(Nil)
  assert file_stream.position(stream, file_stream.CurrentLocation(0)) == Ok(6)
  assert file_stream.close(stream) == Ok(Nil)

  let assert Ok(stream) =
    file_stream.open(tmp_file_name, [
      file_open_mode.Append,
      file_open_mode.Write,
      file_open_mode.Raw,
    ])
  assert file_stream.write_bytes(stream, <<"cd">>) == Ok(Nil)
  assert file_stream.close(stream) == Ok(Nil)

  assert simplifile.read(tmp_file_name) == Ok("0123abcd")
  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

pub fn open_write_existing_file_test() {
  assert simplifile.write(tmp_file_name, "0123456789") == Ok(Nil)

  let assert Ok(stream) = file_stream.open_write(tmp_file_name)
  assert file_stream.position(stream, file_stream.EndOfFile(0)) == Ok(0)
  assert file_stream.write_bytes(stream, <<"ab">>) == Ok(Nil)
  assert file_stream.close(stream) == Ok(Nil)

  assert simplifile.read(tmp_file_name) == Ok("ab")
  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

/// Seeks relative to the end of the file must see data written to the file by
/// other file streams.
///
pub fn end_of_file_position_test() {
  assert simplifile.write(tmp_file_name, "0123") == Ok(Nil)

  let assert Ok(stream_a) =
    file_stream.open(tmp_file_name, [
      file_open_mode.Read,
      file_open_mode.Write,
      file_open_mode.Raw,
    ])
  let assert Ok(stream_b) = file_stream.open_read(tmp_file_name)

  assert file_stream.position(stream_a, file_stream.EndOfFile(0)) == Ok(4)
  assert file_stream.write_bytes(stream_a, <<"4567">>) == Ok(Nil)
  assert file_stream.position(stream_b, file_stream.EndOfFile(0)) == Ok(8)

  assert file_stream.close(stream_a) == Ok(Nil)
  assert file_stream.close(stream_b) == Ok(Nil)
  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

pub fn exclusive_test() {
  let _ = simplifile.delete(tmp_file_name)

  // Exclusive implies write
  let assert Ok(stream) =
    file_stream.open(tmp_file_name, [file_open_mode.Exclusive])
  assert file_stream.write_bytes(stream, <<"Test">>) == Ok(Nil)
  assert file_stream.close(stream) == Ok(Nil)

  assert file_stream.open(tmp_file_name, [
      file_open_mode.Exclusive,
      file_open_mode.Write,
    ])
    == Error(file_stream_error.Eexist)

  assert simplifile.read(tmp_file_name) == Ok("Test")
  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

/// Test reading the info of a file stream opened with delayed writes.
///
pub fn read_file_info_delayed_write_test() {
  let assert Ok(stream) = file_stream.open_write(tmp_file_name)

  assert file_stream.write_bytes(stream, <<"0123456789">>) == Ok(Nil)

  let assert Ok(info) = file_stream.read_file_info(stream)
  assert info.size == option.Some(10)

  assert file_stream.write_bytes(stream, <<"ab">>) == Ok(Nil)
  assert file_stream.close(stream) == Ok(Nil)

  assert file_stream.read_file_info(stream) == Error(file_stream_error.Einval)

  assert simplifile.read(tmp_file_name) == Ok("0123456789ab")
  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

/// Test that a closed file stream that isn't in raw mode returns `Einval`,
/// which is the same as a closed raw file stream.
///
pub fn closed_stream_test() {
  let assert Ok(stream) =
    file_stream.open(tmp_file_name, [file_open_mode.Read, file_open_mode.Write])
  assert file_stream.close(stream) == Ok(Nil)

  assert file_stream.read_bytes(stream, 1) == Error(file_stream_error.Einval)
  assert file_stream.write_bytes(stream, <<1>>)
    == Error(file_stream_error.Einval)
  assert file_stream.position(stream, file_stream.BeginningOfFile(0))
    == Error(file_stream_error.Einval)
  assert file_stream.sync(stream) == Error(file_stream_error.Einval)
  assert file_stream.read_file_info(stream) == Error(file_stream_error.Einval)
  assert file_stream.truncate(stream) == Error(file_stream_error.Einval)
  assert file_stream.close(stream) == Error(file_stream_error.Einval)

  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

@target(erlang)
pub fn closed_stream_text_test() {
  let assert Ok(stream) =
    file_stream.open_write_text(tmp_file_name, text_encoding.Unicode)
  assert file_stream.close(stream) == Ok(Nil)

  assert file_stream.read_line(stream) == Error(file_stream_error.Einval)
  assert file_stream.read_chars(stream, 1) == Error(file_stream_error.Einval)
  assert file_stream.write_chars(stream, "Test")
    == Error(file_stream_error.Einval)
  assert file_stream.set_encoding(stream, text_encoding.Latin1)
    == Error(file_stream_error.Einval)

  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

@target(erlang)
/// A failed translation closes the file stream.
///
pub fn write_chars_after_no_translation_test() {
  let assert Ok(stream) =
    file_stream.open_write_text(tmp_file_name, text_encoding.Latin1)

  assert file_stream.write_chars(stream, "日本")
    == Error(file_stream_error.NoTranslation(
      text_encoding.Unicode,
      text_encoding.Latin1,
    ))
  assert file_stream.write_chars(stream, "Test")
    == Error(file_stream_error.Einval)
  assert file_stream.close(stream) == Error(file_stream_error.Einval)

  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}

@target(erlang)
/// When multiple encodings are specified the last one is used.
///
pub fn multiple_encodings_test() {
  assert simplifile.write(tmp_file_name, "Test") == Ok(Nil)

  let assert Ok(stream) =
    file_stream.open(tmp_file_name, [
      file_open_mode.Read,
      file_open_mode.Encoding(text_encoding.Unicode),
      file_open_mode.Encoding(text_encoding.Latin1),
    ])
  assert file_stream.read_bytes(stream, 4) == Ok(<<"Test">>)
  assert file_stream.close(stream) == Ok(Nil)

  let assert Ok(stream) =
    file_stream.open(tmp_file_name, [
      file_open_mode.Read,
      file_open_mode.Encoding(text_encoding.Latin1),
      file_open_mode.Encoding(text_encoding.Unicode),
    ])
  assert file_stream.read_bytes(stream, 4) == Error(file_stream_error.Enotsup)
  assert file_stream.read_chars(stream, 4) == Ok("Test")
  assert file_stream.close(stream) == Ok(Nil)

  assert simplifile.delete(tmp_file_name) == Ok(Nil)
}
