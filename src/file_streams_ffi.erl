-module(file_streams_ffi).
-export([
    file_open/2,
    file_close/1,
    file_position/2,
    file_write/2,
    file_sync/1,
    file_truncate/1,
    file_read/2,
    file_read_line/1,
    file_read_file_info/1,
    io_setopts/2,
    io_get_line/1,
    io_get_chars/2,
    io_put_chars/2
]).

-include_lib("kernel/include/file.hrl").

% The atoms of the `FileStreamError` variants that have no fields. The
% `NoTranslation` variant is a `{no_translation, From, To}` tuple.
%
-define(FILE_STREAM_ERRORS, [
    eacces, eagain, ebadf, ebadmsg, ebusy, edeadlk, edeadlock, edquot, eexist,
    efault, efbig, eftype, eintr, einval, eio, eisdir, eloop, emfile, emlink,
    emultihop, enametoolong, enfile, enobufs, enodev, enolck, enolink, enoent,
    enomem, enospc, enosr, enostr, enosys, enotblk, enotdir, enotsup, enxio,
    eopnotsupp, eoverflow, eperm, epipe, erange, erofs, espipe, esrch, estale,
    etxtbsy, exdev, eof, invalid_unicode
]).

% Converts the result of a `file` or `io` function so that any error reason is
% a valid `FileStreamError`. Successful results are returned unchanged.
%
result({error, Reason}) -> {error, error_reason(Reason)};
result(Result) -> Result.

% Converts an error reason to a valid `FileStreamError`:
%
% - `terminated` is returned when using a closed non-raw file stream, and
%   `badarg` is returned for invalid arguments, e.g. a negative byte count or a
%   filename containing a null byte. Both are converted to `einval`, which is
%   what a closed raw file stream returns.
%
% - Any other unrecognized error reason is converted to `eio`.
%
error_reason({no_translation, _, _} = Reason) ->
    Reason;
error_reason(terminated) ->
    einval;
error_reason(badarg) ->
    einval;
error_reason(Reason) ->
    case lists:member(Reason, ?FILE_STREAM_ERRORS) of
        true -> Reason;
        false -> eio
    end.

file_open(Filename, Modes) ->
    result(file:open(Filename, Modes)).

% `file:close/1` returns `ok` for a non-raw file stream that is already closed,
% so check for this and return `einval` instead, which is what a closed raw file
% stream returns.
%
file_close(Device) when is_pid(Device), node(Device) =:= node() ->
    case is_process_alive(Device) of
        true -> result(file:close(Device));
        false -> {error, einval}
    end;
file_close(Device) ->
    result(file:close(Device)).

file_position(Device, Location) ->
    result(file:position(Device, Location)).

file_write(Device, Bytes) ->
    result(file:write(Device, Bytes)).

file_sync(Device) ->
    result(file:sync(Device)).

file_truncate(Device) ->
    result(file:truncate(Device)).

file_read(Device, Count) ->
    result(file:read(Device, Count)).

file_read_line(Device) ->
    result(file:read_line(Device)).

io_setopts(Device, Opts) ->
    result(io:setopts(Device, Opts)).

% Wraps file:read_file_info to return the fields of the `#file_info{}` record as
% a tuple, with each field converted to an `Option` because Erlang uses
% `undefined` for values that aren't available. The Gleam code then builds its
% `FileInfo` record from this tuple.
%
% A plain tuple is returned rather than the Gleam `FileInfo` record because
% both records are tagged `file_info` but have different fields, so building
% the Gleam record here would rely on its internal layout and be easily
% confused with the Erlang record.
%
file_read_file_info(Device) ->
    case read_handle_info(Device, [{time, posix}]) of
        {ok, FileInfo} -> {ok, {
            optional(FileInfo#file_info.size),
            optional(FileInfo#file_info.type),
            optional(file_access(FileInfo#file_info.access)),
            optional(FileInfo#file_info.atime),
            optional(FileInfo#file_info.mtime),
            optional(FileInfo#file_info.ctime),
            optional(FileInfo#file_info.mode),
            optional(FileInfo#file_info.links),
            optional(FileInfo#file_info.major_device),
            optional(FileInfo#file_info.minor_device),
            optional(FileInfo#file_info.inode),
            optional(FileInfo#file_info.uid),
            optional(FileInfo#file_info.gid)}};

        {error, Reason} -> {error, error_reason(Reason)}
    end.

% Calling `file:read_file_info/2` on a raw file stream opened with
% `delayed_write` crashes the process that owns the file. This is because
% `raw_file_io_delayed:read_handle_info/2` omits the name of the function to
% call when it forwards the request to that process. Work around this by sending
% the request to that process directly, with the function name included.
%
read_handle_info(
    #file_descriptor{module = raw_file_io_delayed, data = #{pid := Pid, owner := Owner}},
    Opts
) when Owner =:= self() ->
    try
        gen_statem:call(Pid, [read_handle_info, Opts], infinity)
    catch
        exit:{normal, _} -> {error, einval};
        exit:{noproc, _} -> {error, einval}
    end;
read_handle_info(Device, Opts) ->
    file:read_file_info(Device, Opts).

optional(undefined) -> none;
optional(Value) -> {some, Value}.

% Converts a `file_info` access value to the corresponding `FileAccess` variant.
% Only `none` differs, because the Gleam variant is named `NoAccess`.
%
file_access(none) -> no_access;
file_access(Access) -> Access.

% Wraps io:get_line to return `{ok, Data}` on success instead of just `Data`
%
io_get_line(Device) ->
    case io:get_line(Device, "") of
        eof -> eof;
        {error, Reason} -> {error, error_reason(Reason)};
        Data -> {ok, Data}
    end.

% Wraps io:get_chars to return `{ok, Data}` on success instead of just `Data`
%
io_get_chars(Device, Count) ->
    case io:get_chars(Device, "", Count) of
        eof -> eof;
        {error, Reason} -> {error, error_reason(Reason)};
        Data -> {ok, Data}
    end.

% Wraps io:put_chars to return `{ok, nil}` on success instead of just `ok`, and
% to return its exceptions as errors. The `no_translation` exception occurs when
% writing characters that can't be represented in the file stream's encoding,
% and the `terminated` exception occurs when the file stream is closed.
%
io_put_chars(Device, CharData) ->
    try
        case io:put_chars(Device, CharData) of
            ok -> {ok, nil};
            {error, Reason} -> {error, error_reason(Reason)}
        end
    catch
        error:no_translation -> {error, {no_translation, unicode, latin1}};
        error:Exception -> {error, error_reason(Exception)}
    end.
