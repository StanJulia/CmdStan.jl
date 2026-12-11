"""
Error thrown when a Stan program fails to compile.
"""
struct StanModelError <: Exception
    name::String
    message::String
end

Base.showerror(io::IO, e::StanModelError) =
    print(io, "StanModelError: compiling model `", e.name, "` failed:\n", e.message)

"""
    StanModel(name, source; kwargs...)
    StanModel(path_to_stan_file; kwargs...)

A Stan program, compiled once and usable with every CmdStan method.

The model holds *no* method settings, unlike the v10 packages (`SampleModel`,
`OptimizeModel`, ...). Those live in the method objects passed to [`stan`](@ref).

The one-argument form reads a `.stan` file. The model name is the file name
without `.stan`, and the file's directory is added to `include_paths`.

Keyword arguments:

* `tmpdir = mktempdir()`: where the `.stan` file, executable and outputs go.
* `compile = true`: compile now. Otherwise [`stan`](@ref) compiles on first use.
* `stanc_options = String[]`: extra stanc3 flags, e.g. `["--O1"]`.
  They are added to the `STANCFLAGS` already set in CmdStan's `make/local`.
* `cpp_options = Dict()`: make variables, e.g. `Dict("STAN_OPENCL" => true)`.
  `STAN_THREADS` is on unless given: models are built with threads, so
  chains can run in parallel in one CmdStan process.
  `"STAN_THREADS" => false` builds without them, even when CmdStan's
  `make/local` turns them on (`false` leaves a make variable undefined).
* `include_paths = String[]`: directories searched by `#include`.
* `cache = true`: reuse an executable built earlier from the same program,
  options and CmdStan installation (see [`clear_cache`](@ref)).
"""
mutable struct StanModel
    name::String
    source::String
    tmpdir::String
    exec_path::String
    cmdstan_home::String
    stanc_options::Vector{String}
    cpp_options::Dict{String,String}
    include_paths::Vector{String}
    cache::Bool
    info::Union{Nothing,Dict{String,Any}}
    build::Union{Nothing,Dict{String,String}}   # `<exec> info`, read on demand
end

function StanModel(name::AbstractString, source::AbstractString;
        tmpdir::AbstractString = mktempdir(), compile::Bool = true,
        stanc_options::AbstractVector{<:AbstractString} = String[],
        cpp_options::AbstractDict = Dict{String,String}(),
        include_paths::AbstractVector{<:AbstractString} = String[],
        cache::Bool = true)
    isempty(strip(source)) && throw(ArgumentError("Stan program `$name` is empty"))
    tmpdir = abspath(tmpdir)     # make runs in CmdStan's folder
    check_no_space(tmpdir, name)
    isdir(tmpdir) || mkpath(tmpdir)
    base = joinpath(tmpdir, name)
    exec_path = Sys.iswindows() ? base * ".exe" : base
    cpp = Dict{String,String}(string(k) => cpp_value(v) for (k, v) in cpp_options)
    haskey(cpp, "STAN_THREADS") || (cpp["STAN_THREADS"] = "true")
    m = StanModel(name, strip(source), tmpdir, exec_path, "",
        collect(String, stanc_options), cpp, map(abspath, include_paths), cache,
        nothing, nothing)
    compile && compile!(m)
    m
end

function StanModel(file::AbstractString; include_paths = String[], kwargs...)
    endswith(file, ".stan") || throw(ArgumentError(
        "expected a path to a .stan file, got \"$file\". Use StanModel(name, source) for program text."))
    isfile(file) || throw(ArgumentError("Stan file not found: $file"))
    name = splitext(basename(file))[1]
    StanModel(name, read(file, String);
        include_paths = [dirname(abspath(file)); include_paths], kwargs...)
end

# CmdStan's makefiles test `ifdef`: `X=false` would turn X on, `X=` turns it off.
cpp_value(v::Bool) = v ? "true" : ""
cpp_value(v) = string(v)

stan_file(m::StanModel) = joinpath(m.tmpdir, m.name * ".stan")
output_base(m::StanModel) = joinpath(m.tmpdir, m.name)

"""
All stanc3 flags for this model: `stanc_options` plus `--include-paths`.
`paths` replaces `m.include_paths` (see [`make_include_paths`](@ref)).
"""
function stanc_flags(m::StanModel; paths = m.include_paths)
    flags = copy(m.stanc_options)
    isempty(paths) || push!(flags, "--include-paths=" * join(paths, ","))
    flags
end

# CmdStan's makefile splits paths at spaces, so the executable's path (tmpdir
# and model name) cannot contain one.
function check_no_space(tmpdir, name)
    for (what, s) in (("model name", name), ("tmpdir", tmpdir))
        any(isspace, s) && throw(ArgumentError(
            "the $what \"$s\" contains a space, which CmdStan's makefile cannot handle. " *
            "Use a $what without spaces" *
            (what == "tmpdir" ? " (the default, a new temporary folder, has none)." : ".")))
    end
end

"""
`m.include_paths` as passed to make in `STANCFLAGS`, which make splits at
spaces: a path with a space is replaced by a symlink to it in `m.tmpdir`
(`include_<i>`). stanc itself and the cache key use the real paths.
"""
function make_include_paths(m::StanModel)
    map(enumerate(m.include_paths)) do (i, p)
        any(isspace, p) || return p
        link = joinpath(m.tmpdir, "include_$i")
        islink(link) && readlink(link) == p && return link
        rm(link; force = true)
        try
            symlink(p, link; dir_target = true)
        catch e
            throw(ArgumentError("the include path \"$p\" contains a space, which " *
                "CmdStan's makefile cannot handle, and linking to it from $(m.tmpdir) " *
                "failed ($(sprint(showerror, e))). Move it to a folder without spaces."))
        end
        link
    end
end

stanc_path(home = cmdstan_home()) =
    joinpath(home, "bin", Sys.iswindows() ? "stanc.exe" : "stanc")

"""
    compile!(m::StanModel; force = false)

Check the program with `stanc --info`, then build the executable with CmdStan's
makefile. Skips the build when the executable in `m.tmpdir` was built from the
same program and options (its build key, the cache key, is stored next to it
as `<exec>.buildkey`) or, with `m.cache`, when the same program was built
before. `force = true` always rebuilds.
"""
function compile!(m::StanModel; force::Bool = false)
    check_no_space(m.tmpdir, m.name)
    home = cmdstan_home()
    check_cmdstan_version(home)
    m.cmdstan_home = home
    m.build = nothing
    file = stan_file(m)
    if !isfile(file) || read(file, String) != m.source
        write(file, m.source)
    end
    m.info = stanc_info(m)
    key = cache_key(m)
    if !force && isfile(m.exec_path) && built_key(m) == key
        return m
    end
    cached = joinpath(cache_dir(), key, basename(m.exec_path))
    if !force && m.cache && isfile(cached)
        cp(cached, m.exec_path; force = true)
        write(key_file(m), key)
        return m
    end

    # make decides by file times, so an executable newer than the .stan file
    # would be kept even when the options changed: remove it and any leftover
    # intermediates first.
    base = splitext(m.exec_path)[1]
    for f in (m.exec_path, key_file(m), base * ".hpp", base * ".o", base * ".d")
        rm(f; force = true)
    end
    make_vars = ["$k=$v" for (k, v) in sort!(collect(m.cpp_options))]
    cmd = `$(make_command()) -C $home $make_vars $(m.exec_path)`
    # Through the environment (not the make command line) so that CmdStan's
    # own `STANCFLAGS+=` in make/local still applies.
    flags = stanc_flags(m; paths = make_include_paths(m))
    isempty(flags) || (cmd = addenv(cmd, "STANCFLAGS" => join(flags, " ")))
    err = IOBuffer()
    @debug "Building model `$(m.name)`" cmd
    t0 = time()
    ok = success(pipeline(ignorestatus(cmd); stdout = devnull, stderr = err))
    secs = round(time() - t0; digits = 1)
    @debug "Built model `$(m.name)`" ok secs
    ok || throw(StanModelError(m.name, String(take!(err))))
    write(key_file(m), key)
    if m.cache
        mkpath(dirname(cached))
        cp(m.exec_path, cached; force = true)
    end
    m
end

# The build key of the executable in tmpdir (empty if unknown).
key_file(m::StanModel) = m.exec_path * ".buildkey"
built_key(m::StanModel) = isfile(key_file(m)) ? strip(read(key_file(m), String)) : ""

"""
    build_info(m::StanModel) -> Dict{String,String}

How the executable was built, from `<exec> info`: Stan version and the
`STAN_THREADS`, `STAN_MPI`, `STAN_OPENCL` and `STAN_NO_RANGE_CHECKS` flags.
"""
function build_info(m::StanModel)
    m.build === nothing || return m.build
    isfile(m.exec_path) || compile!(m)
    d = Dict{String,String}()
    for line in eachline(cmdstan_cmd(`$(m.exec_path) info`, m.cmdstan_home))
        k, eq, v = partition_eq(line)
        eq && (d[k] = v)
    end
    m.build = d
end

function partition_eq(line)
    i = findfirst('=', line)
    i === nothing ? ("", false, "") : (strip(line[1:i-1]), true, strip(line[i+1:end]))
end

"Whether the executable was built with `STAN_THREADS`."
threaded(m::StanModel) = get(build_info(m), "STAN_THREADS", "false") == "true"

"""
    stanc_info(m::StanModel) -> Dict

Run `stanc --info`: the program's data, parameters, generated quantities and
included files. Throws `StanModelError` with stanc's message on a syntax or
type error, before the slower C++ build starts.
"""
function stanc_info(m::StanModel)
    out, err = IOBuffer(), IOBuffer()
    cmd = `$(stanc_path(m.cmdstan_home)) --info $(stanc_flags(m)) $(stan_file(m))`
    @debug "stanc --info for `$(m.name)`" cmd
    ok = success(pipeline(ignorestatus(cmd); stdout = out, stderr = err))
    ok || throw(StanModelError(m.name, String(take!(err))))
    convert(Dict{String,Any}, JSON.parse(String(take!(out)); dicttype = Dict{String,Any}))
end

"""
    model_info(m::StanModel) -> Dict

`stanc --info` for a compiled model: keys `"inputs"`, `"parameters"`,
`"transformed parameters"`, `"generated quantities"`, each a name ⇒
`Dict("type" => …, "dimensions" => …)`.
"""
function model_info(m::StanModel)
    m.info === nothing && (m.cmdstan_home = cmdstan_home(); write(stan_file(m), m.source);
                           m.info = stanc_info(m))
    m.info
end

# --- executable cache --------------------------------------------------------

cache_dir() = @get_scratch!("executables")

"""
    clear_cache()

Delete all executables cached by CmdStan.jl.
"""
clear_cache() = (rm(cache_dir(); force = true, recursive = true); nothing)

"""
Cache key: everything that changes the executable. That is the program, the
included files, the stanc and make options, the CmdStan installation and its
`make/local`.
"""
function cache_key(m::StanModel)
    ctx = SHA.SHA256_CTX()
    feed(s) = SHA.update!(ctx, codeunits(string(s, '\0')))
    feed(m.source)
    for f in sort(String[get(m.info, "included_files", String[])...])
        feed(f); isfile(f) && feed(read(f, String))
    end
    foreach(feed, stanc_flags(m))
    foreach(feed, sort!(["$k=$v" for (k, v) in m.cpp_options]))
    feed(realpath(m.cmdstan_home)); feed(cmdstan_version(m.cmdstan_home))
    local_mk = joinpath(m.cmdstan_home, "make", "local")
    isfile(local_mk) && feed(read(local_mk, String))
    bytes2hex(SHA.digest!(ctx))[1:16]
end


# --- data checks ---------------------------------------------------------------

"""
    check_data(m::StanModel, data)

Check `data` (a `Dict`, `NamedTuple` or JSON file path) against the program's
`data` block before CmdStan runs. Throws an `ArgumentError` listing every
missing variable, wrong number of dimensions and non-integer value given for an
`int`. Extra entries are allowed, since CmdStan ignores them.
"""
function check_data(m::StanModel, data)
    inputs = get(model_info(m), "inputs", Dict{String,Any}())
    isempty(inputs) && return nothing
    d = data_dict(data)
    problems = String[]
    for name in sort!(collect(keys(inputs)))
        spec = inputs[name]
        if !haskey(d, name)
            push!(problems, "`$name` is missing")
            continue
        end
        x = d[name]
        want = spec["dimensions"]
        got = value_dims(x)
        if got !== nothing && got != want
            push!(problems, "`$name` has $got dimension(s), the program declares $want")
        elseif spec["type"] == "int" && !all_ints(x)
            push!(problems, "`$name` is declared int but has non-integer values")
        end
    end
    isempty(problems) || throw(ArgumentError(
        "data does not match model `$(m.name)`:\n  " * join(problems, "\n  ")))
    nothing
end

check_data(m::StanModel, ::Nothing) = check_data(m, Dict{String,Any}())

data_dict(x::AbstractDict) = Dict{String,Any}(string(k) => v for (k, v) in x)
data_dict(x::NamedTuple) = Dict{String,Any}(string(k) => v for (k, v) in pairs(x))
data_dict(file::AbstractString) = data_dict(JSON.parsefile(file))

# Dimensions as stanc counts them: array dims plus vector/matrix dims.
# `nothing` when they can't be known (empty arrays, unknown types).
value_dims(::Number) = 0
function value_dims(x::AbstractArray)
    isempty(x) && return nothing
    inner = value_dims(first(x))
    inner === nothing ? nothing : ndims(x) + inner
end
value_dims(_) = nothing

all_ints(x::Integer) = !(x isa Bool)
all_ints(::Real) = false     # CmdStan rejects 1.0 for an int
all_ints(x::AbstractArray) = all(all_ints, x)
all_ints(_) = true

function Base.show(io::IO, m::StanModel)
    print(io, "StanModel(\"", m.name, "\", ", isfile(m.exec_path) ? "compiled" : "not compiled", ")")
end
