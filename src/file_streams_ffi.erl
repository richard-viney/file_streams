-module(file_streams_ffi).
-export([file_read_file_info/1, io_get_line/1, io_get_chars/2, io_put_chars/2]).

-include_lib("kernel/include/file.hrl").

optional(undefined) -> none;
optional(Value) -> {some, Value}.

% Converts a `file_info` access value to the corresponding `FileAccess` variant.
% Only `none` differs, because the Gleam variant is named `NoAccess`.
%
file_access(none) -> no_access;
file_access(Access) -> Access.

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

        % A closed non-raw file stream returns `terminated`, which isn't a
        % `FileStreamError`. Return `einval` instead, which is what a closed raw
        % file stream returns.
        {error, terminated} -> {error, einval};
        {error, Error} -> {error, Error}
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

% Wraps io:get_line to return `{ok, Data}` on success instead of just `Data`
%
io_get_line(Device) ->
    case io:get_line(Device, "") of
        eof -> eof;
        {error, Reason} -> {error, Reason};
        Data -> {ok, Data}
    end.

% Wraps io:get_chars to return `{ok, Data}` on success instead of just `Data`
%
io_get_chars(Device, Count) ->
    case io:get_chars(Device, "", Count) of
        eof -> eof;
        {error, Reason} -> {error, Reason};
        Data -> {ok, Data}
    end.

% Wraps io:put_chars to return `{ok, nil}` on success instead of just `ok`, and
% to return the no_translation exception as an error.
%
io_put_chars(Device, CharData) ->
    try
        case io:put_chars(Device, CharData) of
            ok -> {ok, nil};
            {error, Reason} -> {error, Reason}
        end
    catch
        error:no_translation -> {error, {no_translation, unicode, latin1}}
    end.
